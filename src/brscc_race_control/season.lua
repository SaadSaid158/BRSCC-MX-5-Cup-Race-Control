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

-- The biggest season field every calendar circuit can take: a pit box per car, the Safety Car included (OURS: AC
-- needs a box per entry). pitboxes: { [eventIndex] = n } for the installed circuits.
-- -> limit (nil when nothing is known), and the event that sets it
function M.gridLimit(pitboxes)
  local limit, at
  for i in ipairs(R.calendar) do
    local n = pitboxes[i]
    if n and (not limit or n - 1 < limit) then limit, at = n - 1, i end
  end
  return limit, at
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
    local place = 0
    for _, row in ipairs(res and res.rows or {}) do
      round.points[row.name] = row.points or 0
      if row.classified and not row.dsq then place = place + 1; round.pos[row.name] = place end   -- finishing place (tie-breaks)
      round.dsq[row.name] = row.dsq or false
      round.entrants[row.name] = true
      if ev.final then s.finalEntrants[row.name] = true end
    end
    s.rounds[first + k - 1] = round
    ::nextRace::
  end
  s.ppEvent = s.ppEvent or {}                     -- each event's penalty points, for the standings history
  s.ppEvent[s.event] = {}
  for name, d in pairs(m.drivers or {}) do
    s.penaltyPoints[name] = (s.penaltyPoints[name] or 0) + (d.penaltyPoints or 0)
    if (d.penaltyPoints or 0) > 0 then s.ppEvent[s.event][name] = d.penaltyPoints end
    DS.issue(s.dsp, name, d, s.event)
  end
  s.event = s.event + 1
  return true
end

-- Drivers referred over penalty points at the event just finished (NCR Ch.2 App.12 1.6): excluded from the next
-- one only. The season runs inside 12 months, so its total is the 12-month total. OURS: the points stay on the
-- record after the ban, and each further R.penaltyPointReferral points is a new referral.
function M.referred(s)
  local out, last = {}, (s.ppEvent or {})[s.event - 1] or {}
  for name, pp in pairs(s.penaltyPoints) do
    local before = pp - (last[name] or 0)
    if math.floor(pp / R.penaltyPointReferral) > math.floor(before / R.penaltyPointReferral) then out[#out + 1] = name end
  end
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

-- The current event without the player, when they're excluded from it: AC can't run a race with no player car, and
-- the season has to go on. The other drivers must still score, or the ban would cost the player nothing. OURS: they
-- finish every race in championship order (average points per round held, then name), with normal points, no
-- fastest-lap point and no penalties. The rounds are marked simulated. -> false if the player can race.
function M.sitOut(s, player)
  local ev, out = M.currentEvent(s), {}
  for _, n in ipairs(M.excluded(s)) do out[n] = true end
  if not ev or not out[player] then return false end
  local order, score = {}, {}
  for _, e in ipairs(s.entries) do
    if not out[e.name] then
      local sum, n = 0, 0
      for _, rd in pairs(s.rounds) do
        if rd.entrants[e.name] then sum, n = sum + (rd.points[e.name] or 0), n + 1 end
      end
      order[#order + 1], score[e.name] = e.name, n > 0 and sum / n or 0
    end
  end
  table.sort(order, function(a, b)
    if score[a] ~= score[b] then return score[a] > score[b] end
    return a < b
  end)
  local first = M.firstRound(s.event)
  for k = 1, ev.races do
    local rd = { event = s.event, final = ev.final or false, simulated = true, points = {}, dsq = {}, entrants = {}, pos = {} }
    for place, n in ipairs(order) do
      rd.points[n], rd.pos[n], rd.dsq[n], rd.entrants[n] = P.forPosition(place), place, false, true
      if ev.final then s.finalEntrants[n] = true end
    end
    s.rounds[first + k - 1] = rd
  end
  s.ppEvent = s.ppEvent or {}
  s.ppEvent[s.event] = {}
  s.event = s.event + 1
  return true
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
    local pp = s.penaltyPoints[name] or 0
    out[#out + 1] = { name = name, total = total, raw = raw, dropped = dropped, penaltyPoints = pp,
      gross = raw - R.points.penaltyPointMultiplier * pp,
      places = best, allPlaces = all, masters = e.masters or false, rookie = e.rookie or false }
  end
  -- REGS 1.6.2 scores the championship as the best rounds less the 3 lowest. Mid-season the regs don't say how the
  -- table reads (OURS): like club timing sheets, it ranks by gross points less the penalty-point deduction
  -- (REGS 4.2.4), with the net (drops applied) beside it; once the season is over it ranks by the net.
  local final = s.event and M.finished(s)
  local function key(r) return final and r.total or r.gross end
  table.sort(out, function(a, b)
    if key(a) ~= key(b) then return key(a) > key(b) end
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

-- The rounds held so far, in order.
function M.held(s)
  local held = {}
  for r in pairs(s.rounds) do held[#held + 1] = r end
  table.sort(held)
  return held
end

-- The standings as they stood after round r: only rounds up to r, and only the penalty points of events up to
-- r's (a season file from before ppEvent was kept has its penalty points only from its last round on).
function M.standingsAfter(s, r)
  local held = M.held(s)
  local sub = { entries = s.entries, rounds = {}, finalEntrants = s.finalEntrants, penaltyPoints = {} }
  for _, k in ipairs(held) do if k <= r then sub.rounds[k] = s.rounds[k] end end
  local ev = s.rounds[r] and s.rounds[r].event or 0
  if s.ppEvent then
    for e, pp in pairs(s.ppEvent) do
      if e <= ev then for name, n in pairs(pp) do sub.penaltyPoints[name] = (sub.penaltyPoints[name] or 0) + n end end
    end
  elseif r == held[#held] then sub.penaltyPoints = s.penaltyPoints end
  if M.finished(s) and r == held[#held] then sub.event = s.event end
  return M.standings(sub)
end

-- The championship position after every round: { rounds = {r...}, pos = { [name] = { [r] = place } } }
function M.history(s)
  local out = { rounds = M.held(s), pos = {} }
  for _, e in ipairs(s.entries) do out.pos[e.name] = {} end
  for _, r in ipairs(out.rounds) do
    for k, row in ipairs(M.standingsAfter(s, r)) do
      out.pos[row.name] = out.pos[row.name] or {}
      out.pos[row.name][r] = k
    end
  end
  return out
end

-- One driver's season. -> nil if not entered, else { name, position, total, raw, penaltyPoints, masters, rookie,
-- rounds = { {round, event, eventName, place = "1".."NC"/"DSQ"/"-", points, dropped} }, wins, podiums, bestPlace,
-- warnings = { {event, eventName, warning, reason} }, excluded = bool (can't race the next event) }
function M.record(s, name)
  local pos, row
  for k, r in ipairs(M.standings(s)) do if r.name == name then pos, row = k, r end end
  if not row then return nil end
  local rec = { name = name, position = pos, total = row.total, raw = row.raw, penaltyPoints = row.penaltyPoints,
    masters = row.masters, rookie = row.rookie, rounds = {}, wins = 0, podiums = 0, bestPlace = nil, warnings = {} }
  for _, r in ipairs(M.held(s)) do
    local rd = s.rounds[r]
    local place
    if rd.dsq[name] then place = "DSQ"
    elseif rd.pos and rd.pos[name] then
      local p = rd.pos[name]
      place = tostring(p)
      if p == 1 then rec.wins = rec.wins + 1 end
      if p <= 3 then rec.podiums = rec.podiums + 1 end
      if not rec.bestPlace or p < rec.bestPlace then rec.bestPlace = p end
    elseif rd.entrants[name] then place = "NC"
    else place = "-" end
    rec.rounds[#rec.rounds + 1] = { round = r, event = rd.event, eventName = R.calendar[rd.event] and R.calendar[rd.event].name,
      place = place, points = rd.points[name] or 0, dropped = row.dropped[r] or false }
  end
  for _, w in ipairs(s.dsp and s.dsp.log or {}) do
    if w.name == name then
      rec.warnings[#rec.warnings + 1] = { event = w.event, eventName = R.calendar[w.event] and R.calendar[w.event].name,
        warning = w.warning, reason = w.reason }
    end
  end
  for _, n in ipairs(M.excluded(s)) do if n == name then rec.excluded = true end end
  rec.excluded = rec.excluded or false
  return rec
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
