-- raceend.lua: race control waves the chequered flag itself, so the driver gets a cool-down lap. Pure logic, no CSP API.
--
-- AC takes the player's car to its box 5 s after the flag, again and again if it's put back, and won't end a race on
-- request (measured in-game 2026-12-29). REGS 2.8 wants the opposite: slow down progressively, stay behind any competitor
-- ahead and return to the pit lane. So AC is given a longer race than the real one (R.overtimeMin more, race.ini
-- SESSION_0 BRSCC_RACE_MINUTES = the real length) and never sees its end.
local R = require("rules")

local M = {}

function M.new() return { lap = {}, out = false } end

-- A timed race ends when the leader next crosses the line after the time is up; every other car then finishes at its own
-- next crossing. The leader is the first car to reach a lap no other running car has.
-- cars: id -> { lap = laps completed, running = still racing }. leftMs: the real race time left. -> { id = true } flagged now
function M.update(st, cars, leftMs)
  local crossed, flagged = {}, {}
  for id, c in pairs(cars) do
    if st.lap[id] and c.lap > st.lap[id] then crossed[id] = true end
  end
  if leftMs <= 0 then
    if not st.out then
      for id in pairs(crossed) do
        local first = cars[id].running
        for j, o in pairs(cars) do
          if j ~= id and o.running and (st.lap[j] or o.lap) >= cars[id].lap then first = false end
        end
        if first then st.out = true end
      end
    end
    if st.out then flagged = crossed end
  end
  for id, c in pairs(cars) do st.lap[id] = c.lap end
  return flagged
end

-- The order on the boards once the flag is out: a finished car keeps the place it took at the line, whatever it does on
-- the cool-down lap. a, b: { laps = laps completed (with the part lap, for a car still racing), time = at the flag or nil }
function M.before(a, b)
  if a.laps ~= b.laps then return a.laps > b.laps end
  return (a.time or math.huge) < (b.time or math.huge)
end

-- The AI's pace past the flag, km/h, by distance beyond the line: every car slows at the same place, so nobody runs into
-- or past the one ahead (REGS 2.8: progressively and safely, and stay behind any competitor ahead).
function M.coolKmh(distM)
  local s = R.start
  return s.cooldownKmh + math.max(0, 1 - distM / s.cooldownOverM) * (s.cooldownFromKmh - s.cooldownKmh)
end

-- A finished AI car behind another one drops back until it has room: matching its speed, two cars that crossed the line
-- nose to tail stayed there all lap and got alongside at a slow corner (+5 s, seen in-game 2026-12-29).
function M.followKmh(gapM, aheadKmh)
  local s = R.start
  if not (gapM and aheadKmh) or gapM >= s.cooldownGapM then return math.huge end
  return math.max(s.cooldownMinKmh, aheadKmh * s.cooldownEase)
end

-- Is the driver's cool-down lap over? In the pit lane, stopped out on the track, or taking far too long.
-- sinceS: since their flag. stoppedS: standing still.
function M.home(inPit, stoppedS, sinceS)
  return inPit or stoppedS >= R.cooldownStopS or sinceS >= R.cooldownMaxS
end

-- What the driver is told once parked after the cool-down lap: AC's own clock is still running, so it can't be left to that.
-- nextName: the next session, nil after the last. secs: until it loads, nil if it isn't loading by itself.
function M.parked(nextName, secs)
  if not nextName then return { lamps = { "chequered" }, title = "MEETING COMPLETE", line1 = "Leave the track from the Race Control window" } end
  if not secs then return { lamps = { "chequered" }, title = nextName:upper() .. " NEXT", line1 = "Continue from the Race Control window" } end
  return { lamps = { "chequered" }, title = ("%s IN %d S"):format(nextName:upper(), math.max(0, math.ceil(secs))),
    line1 = "Stay in your car", line2 = "It loads by itself. Ignore the time on AC's own apps" }
end

return M
