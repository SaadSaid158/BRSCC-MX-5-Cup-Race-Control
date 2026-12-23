-- contact.lua: the stewards' judgement of a car-to-car contact (stewarding v2, docs/STEWARDING_V2.md).
-- Pure logic, no CSP API (vectors only need .x/.y/.z).
--
-- An incident is judged like a Clerk of the Course would, on several pieces of evidence, in three steps:
--   1. responsibility: who caused it (nose to tail: the car behind; alongside with a significant overlap: the
--      car that moved across onto a car holding its line), or nobody (racing incident);
--   2. severity 0-4 from the consequence (places lost, off the track, spun, high-speed impact), with modifiers
--      (under yellow / SC / Code 60 / FCY, a repeat in the same session);
--   3. sanction from the severity and the session (REGS 4.2.2: qualifying -> grid penalty, race -> time
--      penalty; NCR Ch.2 Annexe A limits).
-- The rules: NCR Ch.12 App.7 1.8 (causing a collision), 1.5 (one move, a car's width, no forcing off). The
-- thresholds are ours (R.contact, marked OURS): Motorsport UK publishes no formula, it judges "significant
-- overlap" in the circumstances, so this is that judgement written down. Every verdict carries its reasons.
local R = require("rules")

local M = {}

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function sub(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end
local function norm(a)
  local l = math.sqrt(dot(a, a))
  if l < 1e-6 then return { x = 0, y = 0, z = 0 } end
  return { x = a.x / l, y = a.y / l, z = a.z / l }
end

-- The two cars in one frame: m along their mean heading, s across it (y is up).
-- Returns gapLong (m, + = b ahead of a), gapLat (m, + = b on a's +s side), each car's lateral speed towards
-- the other (m/s, + = closing), and the overlap (0 = nose to tail, 1 = fully alongside).
function M.geometry(a, b)
  local m = norm({ x = a.look.x + b.look.x, y = 0, z = a.look.z + b.look.z })
  local s = { x = -m.z, y = 0, z = m.x }
  local d = sub(b.pos, a.pos)
  local gapLong, gapLat = dot(d, m), dot(d, s)
  local side = gapLat >= 0 and 1 or -1
  return {
    gapLong = gapLong, gapLat = gapLat,
    aClosing = dot(a.vel, s) * side,
    bClosing = -dot(b.vel, s) * side,
    overlap = math.max(0, math.min(1, 1 - math.abs(gapLong) / R.carLengthM)),
  }
end

-- Did the contact slow this car badly? before: { speedKmh }, after: { speedKmh }
function M.hurt(before, after)
  if not after then return false end
  return before.speedKmh > R.contact.minHurtKmh and after.speedKmh < before.speedKmh * R.contact.hurtSpeedFraction
end

-- Spun: the car points well away from where it's going, at a speed where that matters.
function M.spun(look, vel)
  local sp = math.sqrt(dot(vel, vel))
  if sp < R.contact.spinMinMs then return false end
  return dot(look, vel) / sp < R.contact.spinCos
end

-- What the contact cost one car: 0 nothing, 2 a place lost / off the track / slowed badly, 3 spun or two
-- places or more lost. before: { speedKmh, racePos }, after: { speedKmh, racePos, spun, off }
function M.consequence(before, after)
  if not after then return 0, nil end
  local lost = (before.racePos and after.racePos) and (after.racePos - before.racePos) or 0
  if after.spun then return 3, "spun" end
  if lost >= 2 then return 3, ("lost %d places"):format(lost) end
  if after.off then return 2, "forced off the track" end
  if lost >= 1 then return 2, "lost a place" end
  if M.hurt(before, after) then return 2, "lost most of its speed" end
  return 0, nil
end

-- 1. Responsibility. -> atFault "a" | "b" | nil, kind "rear" | "side", reason
function M.responsibility(a, b)
  local C = R.contact
  local g = M.geometry(a, b)
  if g.overlap < C.significantOverlap and math.abs(g.gapLat) < C.inLineM then
    -- nose to tail: the car behind is responsible (it hit the car ahead)
    local behind = g.gapLong > 0 and "a" or "b"
    return behind, "rear", "hit the car ahead from behind", g
  end
  local aMoved, bMoved = g.aClosing > C.movedMs, g.bClosing > C.movedMs
  local aHeld, bHeld = g.aClosing < C.heldMs, g.bClosing < C.heldMs
  if g.overlap >= C.significantOverlap then
    if aMoved and bHeld then return "a", "side", "moved across onto a car alongside (significant overlap)", g end
    if bMoved and aHeld then return "b", "side", "moved across onto a car alongside (significant overlap)", g end
    return nil, "side", "side by side, both on the move: racing incident", g
  end
  -- a small overlap, off line: the car that moved across onto the other is responsible, else nobody
  if aMoved and not bMoved then return "a", "side", "moved across onto a car with little overlap", g end
  if bMoved and not aMoved then return "b", "side", "moved across onto a car with little overlap", g end
  return nil, "side", "little overlap, neither car clearly responsible: racing incident", g
end

-- a, b: { pos, vel, look, speedKmh, racePos } at the contact; aAfter, bAfter: { speedKmh, racePos, spun, off }
-- some seconds later. mods: { neutralised = bool (yellow / SC / Code 60 / FCY), repeatA = n, repeatB = n
-- (earlier contact penalties this session) }.
-- -> { verdict = "nfa"|"racing_incident"|"warning"|"penalty", atFault = "a"|"b"|nil, severity = 0-4,
--      kind = "rear"|"side", reason = text, ref = text }
function M.judge(a, b, aAfter, bAfter, mods)
  local C = R.contact
  mods = mods or {}
  local atFault, kind, why = M.responsibility(a, b)
  local relKmh = math.abs(a.speedKmh - b.speedKmh)

  -- 2. severity: from the other car's consequence (or the worse of the two, when nobody is to blame)
  local sevA, whatA = M.consequence(a, aAfter)
  local sevB, whatB = M.consequence(b, bAfter)
  local sev, what
  if atFault == "a" then sev, what = sevB, whatB
  elseif atFault == "b" then sev, what = sevA, whatA
  elseif sevA >= sevB then sev, what = sevA, whatA
  else sev, what = sevB, whatB end
  if sev == 0 and relKmh >= C.lightTouchKmh then sev = 1 end
  if sev >= 2 and relKmh >= C.highImpactKmh then sev, what = 4, ("high-speed impact (%.0f km/h closing), %s"):format(relKmh, what) end
  local reasons = { why }
  if what then reasons[#reasons + 1] = "the other car " .. what end
  if sev >= 1 and mods.neutralised then sev = sev + 1; reasons[#reasons + 1] = "under a yellow / Safety Car" end
  local rep = atFault == "a" and mods.repeatA or (atFault == "b" and mods.repeatB) or 0
  if sev >= 1 and atFault and rep > 0 then sev = sev + 1; reasons[#reasons + 1] = "repeat offence this session" end
  sev = math.min(sev, 4)

  local verdict
  if sev == 0 then verdict, atFault = "nfa", nil; reasons = { "contact with no consequence" }
  elseif not atFault then verdict = sev >= 2 and "racing_incident" or "nfa"
  elseif sev == 1 then verdict = "warning"
  else verdict = "penalty" end
  return { verdict = verdict, atFault = atFault, severity = sev, kind = kind,
    reason = table.concat(reasons, "; "), ref = atFault and (kind == "side" and "NCR Ch.12 App.7 1.5, 1.8" or "NCR Ch.12 App.7 1.8") or nil }
end

-- 3. Sanction for a severity in a session (R.contact.sanctions; REGS 4.2.2). -> { kind=, seconds=, places= }
function M.sanction(session, severity)
  local t = R.contact.sanctions[session] or R.contact.sanctions.practice
  return t[math.max(1, math.min(4, severity))]
end

-- Is a contact between these two still open?
function M.between(incidents, a, b)
  for _, inc in ipairs(incidents or {}) do
    if (inc.a == a and inc.b == b) or (inc.a == b and inc.b == a) then return true end
  end
  return false
end

return M
