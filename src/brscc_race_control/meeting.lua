-- meeting.lua: a BRSCC race meeting across sessions. Pure logic, no CSP API; the main script saves
-- it as JSON and relaunches AC between sessions (raceini.lua).
--
-- REGS 2.3.3: qualifying, then races 1, 2 and 3. Race 1's grid is the qualifying order, race 2's is
-- race 1's result and race 3's is race 2's result.
-- Drivers are identified by name: CM renames the AI at every launch, so the meeting owns the entry
-- list and writes it back each time.
local R = require("rules")
local DS = require("standards")
local P = require("points")

local M = {}

M.SESSIONS = {
  { key = "qualifying", name = "Qualifying", type = 2 },
  { key = "race1", name = "Race 1", type = 3 },
  { key = "race2", name = "Race 2", type = 3 },
  { key = "race3", name = "Race 3", type = 3 },
}

-- entries: from raceini.entries (player first). opts: { qualiMinutes=, raceLaps= | raceMinutes=, races= } (OURS: the
-- regulations set race length per event in the Final Instructions; the driver picks them here).
-- races: 3, or 2 at Oulton Park (REGS 2.3.3). The meeting's sessions are qualifying + that many races.
function M.new(id, track, entries, opts)
  local races = opts and opts.races or 3
  local sessions = { M.SESSIONS[1] }
  for k = 1, races do sessions[#sessions + 1] = M.SESSIONS[k + 1] end
  local m = { id = id, track = track, entries = entries, session = 1, results = {}, grids = {}, sessions = sessions,
    opts = { qualiMinutes = opts and opts.qualiMinutes or 15, raceLaps = opts and opts.raceLaps or 10, races = races,
      raceMinutes = opts and opts.raceMinutes or nil },   -- a timed race (minutes) when set, as BRSCC's are
    drivers = {}, test = opts and opts.test or nil }   -- test: a test meeting is never championship
  for _, e in ipairs(entries) do m.drivers[e.name] = { points = 0, penaltyPoints = 0, gridDrop = 0, contactPenalties = 0, contactDsq = false } end
  return m
end

-- a meeting's own session list (older meeting files without one: all three races)
local function list(m) return m.sessions or M.SESSIONS end
function M.current(m) return list(m)[m.session] end
function M.nextSession(m) return list(m)[m.session + 1] end
function M.finished(m) return m.session > #list(m) end

-- the session to write into race.ini
function M.spec(m)
  local s = M.current(m)
  if not s then return nil end
  if s.type == 2 then return { name = s.name, type = 2, minutes = m.opts.qualiMinutes } end
  if m.opts.raceMinutes then   -- timed: AC ends it when the leader crosses the line after the time is up
    return { name = s.name, type = 3, laps = 0, minutes = m.opts.raceMinutes, raceLaps = 0 }
  end
  return { name = s.name, type = 3, laps = m.opts.raceLaps, raceLaps = m.opts.raceLaps }
end

-- Grid drops (REGS 4.2.2 / NCR Ch.2 Annexe A 1.3a, at most R.maxPlacePenalty places). A drop that
-- runs past the back of the grid puts the driver last. OURS: penalties are applied front to back.
function M.applyGridDrops(order, drops)
  local grid = {}
  for i, n in ipairs(order) do grid[i] = n end
  for _, n in ipairs(order) do
    local drop = math.min(drops[n] or 0, R.maxPlacePenalty)
    if drop > 0 then
      local at
      for i, x in ipairs(grid) do if x == n then at = i end end
      table.remove(grid, at)
      table.insert(grid, math.min(at + drop, #grid + 1), n)
    end
  end
  return grid
end

-- Qualifying. rows: { name=, bestMs= (best valid lap or nil), laps= (laps completed) }
-- REGS 2.3.2: fewer than R.minQualifyingLaps laps -> start from the back (in best-time order).
function M.recordQualifying(m, rows)
  local ok, short, dsq = {}, {}, {}
  for _, r in ipairs(rows) do
    if r.dsq then dsq[#dsq + 1] = r
    elseif (r.laps or 0) >= R.minQualifyingLaps then ok[#ok + 1] = r else short[#short + 1] = r end
  end
  local function byBest(a, b)
    if (a.bestMs ~= nil) ~= (b.bestMs ~= nil) then return a.bestMs ~= nil end
    if a.bestMs and a.bestMs ~= b.bestMs then return a.bestMs < b.bestMs end
    return a.name < b.name
  end
  table.sort(ok, byBest); table.sort(short, byBest)
  local order = {}
  for _, r in ipairs(ok) do order[#order + 1] = r.name end
  for _, r in ipairs(short) do order[#order + 1] = r.name end
  -- OURS: retain disqualified qualifiers at the back with no qualifying position.
  for _, r in ipairs(dsq) do order[#order + 1] = r.name end
  m.results.qualifying = { order = order, rows = rows }
  return order
end

-- The lap a timed race is decided on. AC flags every car the first time it crosses the line after the time is up,
-- without waiting for the leader: a leader who crossed just before then does a lap nobody else is allowed to do
-- (seen in-game 2026-12-22: 8 laps against 7, so no time penalty could have cost it the win). NCR Ch.12 App.9 1.12:
-- a flag shown early or late ends the race when it is shown, with the results from the leader's last completed lap.
-- cross: id -> { [lap] = time }, finished: id -> the time it took the flag. -> lap, or nil before the first flag
function M.decidingLap(cross, finished)
  local flag, lap
  for _, t in pairs(finished or {}) do if not flag or t < flag then flag = t end end
  if not flag then return nil end
  for _, laps in pairs(cross or {}) do
    for n, t in pairs(laps) do if t <= flag and (not lap or n > lap) then lap = n end end
  end
  return lap
end

-- Every car's lap and time for a timed race's result, all on the deciding lap, so time penalties always count.
-- The cars AC let do one more lap really raced it, so (OURS) they're placed by where that lap finished: the first of
-- them home gets the leader's time at the deciding lap, the others their gap to it. A last-lap pass counts.
-- finishLap: id -> laps when it took the flag. -> id -> { lap=, time=, pending = still to take the flag }, or nil
function M.timedResult(cross, finished, finishLap)
  local lap = M.decidingLap(cross, finished)
  if not lap then return nil end
  local base, first
  for id, laps in pairs(cross) do
    if laps[lap] then
      base = math.min(base or math.huge, laps[lap])
      if finished[id] and finishLap[id] > lap then first = math.min(first or math.huge, finished[id]) end
    end
  end
  local out = {}
  for id, laps in pairs(cross) do
    if laps[lap] then
      if not finished[id] then out[id] = { lap = lap, time = laps[lap], pending = true }
      elseif finishLap[id] > lap then out[id] = { lap = lap, time = base + finished[id] - first }
      else out[id] = { lap = lap, time = finished[id] } end
    end
  end
  return out
end

-- Race classification, NCR Ch.12 App.9 Art.1.11: classified if the car covered at least 80% of the
-- winner's laps (decimals disregarded) and crossed the finish line, not in the pit lane, under its own
-- power within four minutes of the winner.
-- rows: { name=, laps=, finishMs= (session time it took the flag; nil if it didn't), penaltyS=,
--         dsq=, bestMs= (best valid lap), retiredMs= (session time it retired) }
-- The order is also the next grid's: cars that took the flag, then the retirements, last to retire first (BRSCC
-- Final Instructions 2024 s.12), then disqualified cars. live: cars are still racing, so keep a car that hasn't
-- taken the flag yet in its place by laps.
-- Returns ordered rows with .classified and .points; also stores them in the meeting.
function M.classifyRace(rows, live)
  local out = {}
  for _, r in ipairs(rows) do out[#out + 1] = r end
  local function key(r) return r.finishMs and (r.finishMs + (r.penaltyS or 0) * 1000) or nil end
  table.sort(out, function(a, b)
    if (a.dsq or false) ~= (b.dsq or false) then return not a.dsq end
    if not live then
      if (a.finishMs ~= nil) ~= (b.finishMs ~= nil) then return a.finishMs ~= nil end
      if not a.finishMs then
        local ra, rb = a.retiredMs or math.huge, b.retiredMs or math.huge   -- never retired: still going at the end
        if ra ~= rb then return ra > rb end
      end
    end
    if a.laps ~= b.laps then return a.laps > b.laps end
    local ka, kb = key(a), key(b)
    if ka and kb and ka ~= kb then return ka < kb end
    if (ka ~= nil) ~= (kb ~= nil) then return ka ~= nil end
    return a.name < b.name
  end)
  local winner
  for _, r in ipairs(out) do if not r.dsq and r.finishMs then winner = r; break end end
  local minLaps = winner and math.floor(winner.laps * R.classification.minFraction) or math.huge
  for _, r in ipairs(out) do
    r.classified = winner ~= nil and not r.dsq and r.finishMs ~= nil and r.laps >= minLaps
      and r.finishMs - winner.finishMs <= R.classification.afterWinnerS * 1000
  end
  local fastest
  for _, r in ipairs(out) do
    if r.bestMs and not r.dsq and (not fastest or r.bestMs < fastest.bestMs) then fastest = r end
  end
  local res = {}
  for _, r in ipairs(out) do res[#res + 1] = { id = r.name, classified = r.classified, dsq = r.dsq } end
  local pts = P.race(res, fastest and { id = fastest.name, valid = true } or nil)
  local place = 0
  for _, r in ipairs(out) do
    r.points, r.place, r.bonus = pts[r.name] or 0, nil, nil
    if r.classified then
      place = place + 1
      r.place = place
      r.bonus = r.points > P.forPosition(place)
    end
  end
  return out, fastest and fastest.name or nil
end

-- Record the current race: classification, points, and the order the next grid comes from.
-- void: race control intervened through the Clerk panel (a test): the result is kept and the next grid
-- still comes from it, but nobody scores.
function M.recordRace(m, rows, void)
  local s = M.current(m)
  local out, fastest = M.classifyRace(rows)
  local order = {}
  for _, r in ipairs(out) do
    order[#order + 1] = r.name
    local d = m.drivers[r.name]
    if d and not void then d.points = d.points + r.points end
  end
  m.results[s.key] = { order = order, rows = out, fastest = fastest, void = void or nil }
  return out
end

-- REGS 4.2.2(iii): a driving-standards offender who isn't classified can't serve a time penalty: it becomes a
-- grid penalty in the next race. out: classified rows (classifyRace); conductS: name -> seconds of time
-- penalties for driving standards. -> { {name=, places=}, ... }
function M.notClassifiedGridDrops(out, conductS)
  local drops = {}
  for _, r in ipairs(out or {}) do
    if not r.classified and not r.dsq and (conductS[r.name] or 0) > 0 then
      drops[#drops + 1] = { name = r.name, places = R.contact.notClassifiedGridPlaces }
    end
  end
  return drops
end

-- Carry this session's stewards' ledger: penalty points accumulate; grid drops wait for the next race.
function M.carryLedger(m, ledger)
  for name, l in pairs(ledger or {}) do
    local d = m.drivers[name]
    if d then
      d.penaltyPoints = d.penaltyPoints + (l.penaltyPoints or 0)
      d.gridDrop = d.gridDrop + (l.gridDrop or 0)
      d.contactPenalties = (d.contactPenalties or 0) + (l.contactPenalties or 0)
      d.contactDsq = d.contactDsq or l.contactDsq or false
    end
  end
end

-- The Organisers' review of the meeting under the BRSCC Driving Standards Policy 2026: the drivers due a
-- Yellow or Red Warning -> { {name=, outcome=, reason=}, ... } by name. The season issues them.
function M.standardsReview(m)
  local out = {}
  for name, d in pairs(m.drivers) do
    local o, why = DS.review(d)
    if o ~= "nfa" then out[#out + 1] = { name = name, outcome = o, reason = why } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Move to the next session and work out its grid (nil for qualifying: cars leave the pits).
function M.advance(m)
  local prev = M.current(m)
  m.session = m.session + 1
  local s = M.current(m)
  if not s or s.type ~= 3 then return nil end
  local from = m.results[prev.key]
  local order = from and from.order or {}
  local drops = {}
  for name, d in pairs(m.drivers) do drops[name] = d.gridDrop; d.gridDrop = 0 end
  local grid = M.applyGridDrops(order, drops)
  m.grids[s.key] = grid
  return grid
end

-- Remove a name that was never a competitor (the Safety Car in meetings made before it was excluded).
function M.dropEntrant(m, name)
  local keep = {}
  for _, e in ipairs(m.entries or {}) do if e.name ~= name then keep[#keep + 1] = e end end
  m.entries = keep
  if m.drivers then m.drivers[name] = nil end
end

-- Meeting standings: points across the races so far, highest first.
function M.standings(m)
  local t = {}
  for name, d in pairs(m.drivers) do t[#t + 1] = { name = name, points = d.points, penaltyPoints = d.penaltyPoints } end
  table.sort(t, function(a, b)
    if a.points ~= b.points then return a.points > b.points end
    return a.name < b.name
  end)
  return t
end

return M
