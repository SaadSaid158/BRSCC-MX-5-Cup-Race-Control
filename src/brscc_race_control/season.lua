-- season.lua: the 2026 championship across meetings (REGS 1.5-1.6, 4.2.4). Pure logic, no CSP API.
--
-- The season owns the entry list, like a meeting does: CM renames the AI at every launch, and the same
-- drivers have to race all year. Each event in R.calendar contributes its races as rounds (20 in all).
-- Season totals use points.season: best scores less the 3 lowest; DSQ rounds can't be dropped; final-event
-- rounds can't be dropped unless the driver took part in the final; penalty points x3 deducted.
local R = require("rules")
local P = require("points")
local DS = require("standards")

local M = {}

function M.new(id, entries)
  return { id = id, entries = entries, event = 1, rounds = {}, penaltyPoints = {}, finalEntrants = {}, dsp = DS.new() }
end

-- the next event on the calendar, or nil when the season is over
function M.currentEvent(s) return R.calendar[s.event] end
function M.finished(s) return s.event > #R.calendar end

-- first round number of an event (rounds are numbered across the season: 1-3, 4-5, 6-8, ...)
function M.firstRound(eventIndex)
  local r = 1
  for k = 1, eventIndex - 1 do r = r + R.calendar[k].races end
  return r
end

-- Add a finished meeting (meeting.lua) as the current event's rounds, then move to the next event.
function M.addMeeting(s, m)
  if m.test then return false end                     -- a test meeting never counts
  local ev = R.calendar[s.event]
  local first = M.firstRound(s.event)
  for k = 1, ev.races do
    local res = m.results["race" .. k]
    if res and res.void then goto nextRace end         -- a voided (Clerk-panel test) race isn't a round at all
    local round = { event = s.event, final = ev.final or false, points = {}, dsq = {}, entrants = {}, pos = {} }
    for k2, row in ipairs(res and res.rows or {}) do
      round.points[row.name] = row.points or 0
      if row.classified and not row.dsq then round.pos[row.name] = k2 end   -- finishing place (tie-breaks)
      round.dsq[row.name] = row.dsq or false
      round.entrants[row.name] = true
      if ev.final then s.finalEntrants[row.name] = true end
    end
    s.rounds[first + k - 1] = round
    ::nextRace::
  end
  for name, d in pairs(m.drivers or {}) do
    s.penaltyPoints[name] = (s.penaltyPoints[name] or 0) + (d.penaltyPoints or 0)
    DS.issue(s.dsp, name, d, s.event)
  end
  s.event = s.event + 1
  return true
end

-- Drivers at or over the penalty-point referral threshold (NCR Ch.2 App.12 1.6): excluded from the
-- next round. The season runs inside 12 months, so its total is the 12-month total.
function M.referred(s)
  local out = {}
  for name, pp in pairs(s.penaltyPoints) do if pp >= R.penaltyPointReferral then out[#out + 1] = name end end
  table.sort(out)
  return out
end

-- Drivers who can't race the next event: referred over penalty points, or suspended after a Red Warning.
function M.excluded(s)
  local out, seen = {}, {}
  for _, n in ipairs(M.referred(s)) do out[#out + 1] = n; seen[n] = true end
  for n in pairs(s.dsp.suspended) do
    if not seen[n] and DS.suspendedFor(s.dsp, n, s.event) then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- Standings: { {name=, total=, raw=, dropped = {round=true}, penaltyPoints=}, ... } best first.
-- Rounds a driver missed count as 0 (REGS 1.6.2 drops apply to every round held).
function M.standings(s)
  local held = {}
  for r in pairs(s.rounds) do held[#held + 1] = r end
  table.sort(held)
  local out = {}
  for _, e in ipairs(s.entries) do
    local name = e.name
    local rounds, raw = {}, 0
    for i, r in ipairs(held) do
      local rd = s.rounds[r]
      rounds[i] = { points = rd.points[name] or 0, dsq = rd.dsq[name] or false, finalEvent = rd.final }
      raw = raw + rounds[i].points
    end
    local total, droppedIdx = P.season(rounds, s.finalEntrants[name] or false, s.penaltyPoints[name] or 0)
    local dropped = {}
    for i in pairs(droppedIdx) do dropped[held[i]] = true end
    -- finishing places, for ties (NCR Ch.4 App.3 Art.4: REGS 1.6.3): in the counting rounds, then in all
    local best, all = {}, {}
    for _, r in ipairs(held) do
      local p = s.rounds[r].pos and s.rounds[r].pos[name]
      if p then
        all[p] = (all[p] or 0) + 1
        if not dropped[r] then best[p] = (best[p] or 0) + 1 end
      end
    end
    out[#out + 1] = { name = name, total = total, raw = raw, dropped = dropped, penaltyPoints = s.penaltyPoints[name] or 0,
      places = best, allPlaces = all, masters = e.masters or false, rookie = e.rookie or false }
  end
  table.sort(out, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    local c = M.tieBreak(a, b)
    if c ~= 0 then return c < 0 end
    return a.name < b.name
  end)
  return out
end

-- NCR Ch.4 App.3 Art.4.1 (REGS 1.6.3): equal points -> most wins, then most seconds and so on, in the best scoring
-- rounds (a, b); then the same over all rounds (c). -> -1 a ahead, 1 b ahead, 0 still level
function M.tieBreak(a, b)
  for _, key in ipairs({ "places", "allPlaces" }) do
    local pa, pb = a[key] or {}, b[key] or {}
    for p = 1, 60 do
      local x, y = pa[p] or 0, pb[p] or 0
      if x ~= y then return x > y and -1 or 1 end
    end
  end
  return 0
end

-- The Masters Trophy (REGS 1.4.1: registered drivers 45 or over; 1.6.2: same scoring and drops) and the Rookie
-- Trophy (1.4.1: fewer than 4 circuit races at registration; 1.7.3: the highest placed rookie in the overall
-- standings). kind: "masters" | "rookie" -> the overall standings filtered to those drivers, in order.
function M.trophy(s, kind)
  local out = {}
  for _, r in ipairs(M.standings(s)) do if r[kind] then out[#out + 1] = r end end
  return out
end

-- Who is a Masters driver or a Rookie (REGS 1.4.1). The game knows neither age nor racing record, so (OURS): the
-- player says so in Settings; an AI driver is picked from its name, steadily, so it stays the same all season.
function M.tagEntries(entries, playerMasters, playerRookie)
  for _, e in ipairs(entries) do
    if e.isPlayer then
      e.masters, e.rookie = playerMasters or false, playerRookie or false
    else
      local h = 0
      for k = 1, #e.name do h = (h * 131 + e.name:byte(k) * 7919) % 2147483647 end
      local roll = math.floor(h / 97) % 100
      e.masters = roll < R.season.aiMastersPct
      e.rookie = not e.masters and roll >= 100 - R.season.aiRookiePct
    end
  end
  return entries
end

return M
