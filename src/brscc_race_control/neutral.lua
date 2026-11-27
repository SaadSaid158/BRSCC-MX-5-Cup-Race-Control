-- neutral.lua: race neutralisations, the rules side (M3). Pure logic, no CSP API.
--   * Safety Car, NCR Ch.12 App.8 Art.2. AC has no SC car, so race control runs a virtual one (the
--     caller paces the leader and queues the field with AI caps); this module decides the phases.
--   * Code 60, NCR Ch.12 App.8 Art.3 (a per-event option).
-- Overtaking checks (no passing under the SC, before the green at the restart, or under Code 60) use the
-- same order-and-progress check as the cool-down lap (cooldown.lua).
local R = require("rules")

local M = {}

-- ── Safety Car ────────────────────────────────────────────────────────────────────────────────
-- phases: "none" -> "deployed" (SC board at every post, no overtaking) -> "in_lap" (lights off, the leader
-- sets the pace, still no overtaking) -> back to "none" when the leader reaches the line: the green, and no
-- overtaking until each car has crossed the control line itself (2.12).
function M.newSC(trackLengthM)
  return { phase = "none", stoppedT = 0, clearT = 0, deployLap = nil,
    lightsOffAt = 1 - R.scLightsOffLapFraction(trackLengthM or 0),   -- 2.10: lap fraction where lights go off
    greenRacing = false }
end

-- ev: { started = bool (race is under way), stoppedOnTrack = bool (a car stopped ON the track: double
--       yellow), hazards = bool (any hazard), leaderLap = int, leaderSpline = 0..1, leaderCrossed = bool }
-- Returns an event or nil: "deploy" | "lights_off" | "green".
function M.updateSC(st, dt, ev)
  if ev.started and st.phase == "none" then st.greenRacing = true end
  if st.phase == "none" then
    st.stoppedT = ev.stoppedOnTrack and st.stoppedT + dt or 0
    if ev.started and st.stoppedT >= R.sc.deployAfterS then
      st.phase, st.deployLap, st.clearT, st.stoppedT = "deployed", ev.leaderLap or 0, 0, 0
      return "deploy"
    end
  elseif st.phase == "deployed" then
    st.clearT = ev.hazards and 0 or st.clearT + dt
    local lapsOut = (ev.leaderLap or 0) - st.deployLap
    -- 2.9 + 2.10: out for at least R.sc.minLaps, hazards gone, then lights off at the 2.10 point of the lap
    if lapsOut >= R.sc.minLaps and st.clearT >= R.sc.clearForS and (ev.leaderSpline or 0) >= st.lightsOffAt then
      st.phase = "in_lap"
      return "lights_off"
    end
  elseif st.phase == "in_lap" then
    if ev.leaderCrossed then
      st.phase = "none"
      return "green"
    end
  end
  return nil
end

function M.scActive(st) return st.phase == "deployed" or st.phase == "in_lap" end

-- App.9 1.13: a race run entirely under the Safety Car is null and void (no green racing at all).
function M.raceVoid(st) return not st.greenRacing end

-- ── Code 60 ───────────────────────────────────────────────────────────────────────────────────
-- phases: "none" -> "countdown" (>= 15 s, 3.2) -> "active" (purple board waved for the first lap, then
-- held; 60 km/h; no green flags, 3.3-3.5) -> "ending" ("prepare to go green", 3.7) -> "none" with the
-- green shown everywhere at once (3.8).
function M.newC60() return { phase = "none", t = 0, clearT = 0, cars = {} } end

function M.callC60(st, leaderLap)
  if st.phase ~= "none" then return false end
  st.phase, st.t, st.startLap, st.clearT = "countdown", 0, leaderLap or 0, 0
  return true
end

-- ev: { hazards = bool, leaderLap = int }. Returns "active" | "prepare_green" | "green" | nil.
function M.updateC60(st, dt, ev)
  st.t = st.t + dt
  if st.phase == "countdown" and st.t >= R.code60.countdownS then
    st.phase, st.t = "active", 0
    return "active"
  elseif st.phase == "active" then
    st.clearT = ev.hazards and 0 or st.clearT + dt
    if st.clearT >= R.sc.clearForS then st.phase, st.t = "ending", 0; return "prepare_green" end
  elseif st.phase == "ending" and st.t >= R.code60.greenCountdownS then
    st.phase = "none"
    return "green"
  end
  return nil
end

-- 3.3: the board is waved for at least the first lap, then held stationary.
function M.c60Board(st, leaderLap)
  if st.phase == "countdown" then return "countdown" end
  if st.phase ~= "active" and st.phase ~= "ending" then return nil end
  return (leaderLap or 0) <= st.startLap and "waved" or "stationary"
end

-- 3.5: over R.code60Kmh (+ tolerance) for R.code60.overForS while Code 60 is on. True once per breach.
function M.c60Speeding(st, id, kmh, dt)
  local c = st.cars[id]
  if not c then c = { overT = 0, flagged = false }; st.cars[id] = c end
  if (st.phase ~= "active" and st.phase ~= "ending") or kmh <= R.code60Kmh + R.code60.toleranceKmh then
    c.overT, c.flagged = 0, false
    return false
  end
  c.overT = c.overT + dt
  if c.overT >= R.code60.overForS and not c.flagged then c.flagged = true; return true end
  return false
end

return M
