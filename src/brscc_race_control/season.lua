-- season.lua: the 2026 championship across meetings (REGS 1.5-1.6, 4.2.4). Pure logic, no CSP API.
--
-- The season owns the entry list, like a meeting does: CM renames the AI at every launch, and the same
-- drivers have to race all year. Each event in R.calendar contributes its races as rounds (20 in all).
-- Season totals use points.season: best scores less the 3 lowest; DSQ rounds can't be dropped; final-event
-- rounds can't be dropped unless the driver took part in the final; penalty points x3 deducted.
local R = require("rules")
local P = require("points")

local M = {}

function M.new(id, entries)
  return { id = id, entries = entries, event = 1, rounds = {}, penaltyPoints = {}, finalEntrants = {} }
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
  local ev = R.calendar[s.event]
  local first = M.firstRound(s.event)
  for k = 1, ev.races do
    local res = m.results["race" .. k]
    local round = { event = s.event, final = ev.final or false, points = {}, dsq = {}, entrants = {} }
    for _, row in ipairs(res and res.rows or {}) do
      round.points[row.name] = row.points or 0
      round.dsq[row.name] = row.dsq or false
      round.entrants[row.name] = true
      if ev.final then s.finalEntrants[row.name] = true end
    end
    s.rounds[first + k - 1] = round
  end
  for name, d in pairs(m.drivers or {}) do
    s.penaltyPoints[name] = (s.penaltyPoints[name] or 0) + (d.penaltyPoints or 0)
  end
  s.event = s.event + 1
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
    out[#out + 1] = { name = name, total = total, raw = raw, dropped = dropped, penaltyPoints = s.penaltyPoints[name] or 0 }
  end
  table.sort(out, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    return a.name < b.name
  end)
  return out
end

return M
