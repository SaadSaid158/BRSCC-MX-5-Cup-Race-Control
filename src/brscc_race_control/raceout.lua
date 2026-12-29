-- raceout.lua: the official result in the form of AC's own out/race_out.json, which Content Manager reads when AC closes.
-- Needed when race control runs the finish (raceend.lua): AC never ends that race, so it writes no result itself.
-- Pure logic, no CSP API.
local M = {}

-- d: { track = CM's track id, session =, minutes =, cars = { { name, car, skin } } in car index order from 0,
--      order = car indices in the official order, cross = index -> { [lap] = session ms at the line } }
function M.build(d)
  local laps, total, best = {}, {}, {}
  for k in ipairs(d.cars) do
    local times, n, last, b = d.cross[k - 1] or {}, 0, 0, nil
    while times[n + 1] do
      n = n + 1
      local ms = math.floor(times[n] - last)
      laps[#laps + 1] = { lap = n - 1, car = k - 1, sectors = {}, time = ms, cuts = 0, tyre = "" }
      if not b or ms < b.time then b = { car = k - 1, time = ms, lap = n - 1 } end
      last = times[n]
    end
    total[k] = n
    if b then best[#best + 1] = b end
  end
  return { track = d.track, number_of_sessions = 1, players = d.cars,
    sessions = { { event = 0, name = d.session, type = 3, lapsCount = 0, duration = d.minutes, laps = laps, lapstotal = total,
      bestLaps = best, raceResult = d.order } }, extras = { { name = "bestlap", time = 0 } } }
end

return M
