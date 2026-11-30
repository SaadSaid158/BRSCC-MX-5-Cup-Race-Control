-- contact.lua: the stewards' judgement of a car-to-car contact, from the evidence at the moment of
-- contact and a few seconds after it. Pure logic, no CSP API (vectors only need .x/.y/.z).
--
-- The rules it applies: NCR Ch.12 App.7 1.8 (causing a collision is penalised) and 1.5 (one change of
-- direction; leave a car's width; no forcing a car off). How the evidence maps to a verdict is ours
-- (R.contact, marked OURS): Motorsport UK publishes no formula, so this is the clerk's judgement
-- written down, and every verdict carries its reasons for the log.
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
-- Returns gapLong (m, + = b ahead of a), gapLat (m, + = b on a's +s side), and each car's lateral
-- speed towards the other (m/s, + = closing).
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
  }
end

-- Did the contact cost this car? before: { speedKmh }, after: { spun = bool, speedKmh = n }
function M.hurt(before, after)
  if not after then return false end
  if after.spun then return true end
  return before.speedKmh > R.contact.minHurtKmh and after.speedKmh < before.speedKmh * R.contact.hurtSpeedFraction
end

-- Spun: the car points well away from where it's going, at a speed where that matters.
function M.spun(look, vel)
  local sp = math.sqrt(dot(vel, vel))
  if sp < R.contact.spinMinMs then return false end
  return dot(look, vel) / sp < R.contact.spinCos
end

-- a, b: { pos, vel, look, speedKmh } at contact; aAfter, bAfter: { spun, speedKmh } settleS later.
-- -> { verdict = "nfa"|"noted"|"penalty", atFault = "a"|"b"|nil, kind = "rear"|"side", reason, ref }
function M.judge(a, b, aAfter, bAfter)
  local C = R.contact
  local g = M.geometry(a, b)
  local aHurt, bHurt = M.hurt(a, aAfter), M.hurt(b, bAfter)
  local relKmh = math.abs(a.speedKmh - b.speedKmh)

  -- Nose to tail: more than an overlap apart along the road, and in line across it.
  if math.abs(g.gapLong) >= C.rearOverlapM and math.abs(g.gapLat) < C.inLineM then
    local behind = g.gapLong > 0 and "a" or "b"
    local victimHurt = (behind == "a") and bHurt or aHurt
    if victimHurt then
      return { verdict = "penalty", atFault = behind, kind = "rear",
        reason = "hit the car ahead from behind; it spun or was forced to lose the place", ref = "NCR Ch.12 App.7 1.8" }
    end
    if relKmh < C.lightTouchKmh then
      return { verdict = "nfa", kind = "rear", reason = "light touch from behind, no consequence" }
    end
    return { verdict = "noted", atFault = behind, kind = "rear",
      reason = ("contact from behind, %.0f km/h closing, no consequence"):format(relKmh), ref = "NCR Ch.12 App.7 1.8" }
  end

  -- Alongside: one car closing while the other holds its line is the one at fault.
  local aMoved, bMoved = g.aClosing > C.movedMs, g.bClosing > C.movedMs
  local aHeld, bHeld = g.aClosing < C.heldMs, g.bClosing < C.heldMs
  local culprit = nil
  if aMoved and bHeld then culprit = "a" elseif bMoved and aHeld then culprit = "b" end
  if culprit then
    local victimHurt = (culprit == "a") and bHurt or aHurt
    if victimHurt then
      return { verdict = "penalty", atFault = culprit, kind = "side",
        reason = "moved across onto a car alongside; it spun or was forced off", ref = "NCR Ch.12 App.7 1.5, 1.8" }
    end
    return { verdict = "noted", atFault = culprit, kind = "side",
      reason = "moved across onto a car alongside, no consequence", ref = "NCR Ch.12 App.7 1.5" }
  end
  if aHurt or bHurt then
    return { verdict = "noted", kind = "side", reason = "side-by-side contact, both on the move: racing incident" }
  end
  return { verdict = "nfa", kind = "side", reason = "side-by-side touch, no consequence" }
end

return M
