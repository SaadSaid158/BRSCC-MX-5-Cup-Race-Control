-- neutral.lua: race neutralisations, the rules side (M3). Pure logic, no CSP API.
--   * Safety Car, NCR Ch.12 App.8 Art.2. AC has no SC car, so race control runs a virtual one (the
--     caller paces the leader and queues the field with AI caps); this module decides the phases.
--   * Code 60, NCR Ch.12 App.8 Art.3, and Full Course Yellow, Art.4: per-event options (the BRSCC regs
--     name only the Safety Car, REGS 2.12; an event's Final Instructions can add these).
-- Overtaking checks (no passing under the SC, before the green at the restart, or under Code 60) use the
-- same order-and-progress check as the cool-down lap (cooldown.lua).
local R = require("rules")

local M = {}

-- ── Safety Car ────────────────────────────────────────────────────────────────────────────────
-- phases: "none" -> "deployed" (SC board at every post, no overtaking) -> "in_lap" (lights off, the leader
-- sets the pace, still no overtaking) -> back to "none" when the leader reaches the line: the green, and no
-- overtaking until each car has crossed the control line itself (2.12).
-- OURS: shadow the nearest moving competitor on the initial trip to the pits.
-- The ceiling is only an AI hint. Never wait indefinitely behind a stalled car.
function M.stagingCap(gapM, speedKmh)
  local cfg = R.sc.staging
  if not gapM or gapM >= cfg.followM then return R.sc.outLapKmh end
  return math.max(cfg.minKmh, math.min(R.sc.outLapKmh,
    speedKmh - cfg.gainKmhPerM * (cfg.followM - gapM)))
end

function M.newSC(trackLengthM)
  return { phase = "none", stoppedT = 0, clearT = 0, deployLap = nil,
    lightsOffAt = 1 - R.scLightsOffLapFraction(trackLengthM or 0),   -- 2.10: lap fraction where lights go off
    greenRacing = false }
end

-- ev: { started = bool (race is under way), stoppedOnTrack = bool (a car stopped ON the track: double
--       yellow), hazards = bool (any hazard), leaderLap = int, leaderSpline = 0..1, leaderCrossed = bool,
--       clerkDeploy / clerkIn = bool (Race Control panel: deploy now / bring it in this lap) }
-- Returns an event or nil: "deploy" | "lights_off" | "green".
function M.updateSC(st, dt, ev)
  if ev.started and st.phase == "none" then st.greenRacing = true end
  if st.phase == "none" then
    st.stoppedT = ev.stoppedOnTrack and st.stoppedT + dt or 0
    if ev.started and (st.stoppedT >= R.sc.deployAfterS or ev.clerkDeploy) then
      st.phase, st.deployLap, st.clearT, st.stoppedT = "deployed", ev.leaderLap or 0, 0, 0
      st.deploySpline = ev.leaderSpline or 0
      return "deploy"
    end
  elseif st.phase == "deployed" then
    st.clearT = ev.hazards and 0 or st.clearT + dt
    local lapsOut = (ev.leaderLap or 0) - st.deployLap + (ev.leaderSpline or 0) - (st.deploySpline or 0)
    -- 2.9 + 2.10: out for at least R.sc.minLaps, hazards gone, then lights off at the 2.10 point of the lap
    if not ev.waitingForExit and (ev.clerkIn or (lapsOut >= R.sc.minLaps and st.clearT >= R.sc.clearForS and (ev.leaderSpline or 0) >= st.lightsOffAt)) then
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
  elseif st.phase == "ending" and ev.hazards then
    st.phase, st.clearT = "active", 0
    return "remain"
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

-- Speed limit check shared by Code 60 and FCY: over limit + tolerance for overForS. True once per breach.
local function speeding(st, id, kmh, dt, limit, tol, forS, slowS)
  local c = st.cars[id]
  if not c then c = { overT = 0, flagged = false }; st.cars[id] = c end
  if (st.phase ~= "active" and st.phase ~= "ending") or kmh <= limit + tol
      or (st.phase == "active" and (st.t or 0) < slowS)          -- still slowing down after the board
      or (c.prevKmh and (c.prevKmh - kmh) / math.max(dt, 1e-3) >= R.code60.slowingKmhS) then  -- slowing: complying
    c.prevKmh = kmh
    c.overT, c.flagged = 0, false
    return false
  end
  c.prevKmh = kmh
  c.overT = c.overT + dt
  if c.overT >= forS and not c.flagged then c.flagged = true; return true end
  return false
end

-- 3.5: over R.code60Kmh while Code 60 is on.
function M.c60Speeding(st, id, kmh, dt)
  return speeding(st, id, kmh, dt, R.code60Kmh, R.code60.toleranceKmh, R.code60.overForS, R.code60.slowDownS)
end

-- ── Full Course Yellow ────────────────────────────────────────────────────────────────────────
-- NCR App.8 Art.4: 80 km/h, single file, no overtaking from the moment it's declared (4.5-4.6); ended with
-- the same prepare-to-go-green countdown as Code 60 (4.9-4.11); the CoC can escalate it to a full Safety
-- Car (4.12); FCY laps count (4.14). phases: "none" -> "active" -> "ending" -> "none".
function M.newFCY() return { phase = "none", t = 0, clearT = 0, stoppedT = 0, cars = {} } end

function M.callFCY(st)
  if st.phase ~= "none" then return false end
  st.phase, st.t, st.clearT, st.stoppedT = "active", 0, 0, 0
  return true
end

-- ev: { hazards = bool, stoppedOnTrack = bool }. Returns "prepare_green" | "green" | "escalate_sc" | nil.
function M.updateFCY(st, dt, ev)
  st.t = st.t + dt
  if st.phase == "active" then
    st.stoppedT = ev.stoppedOnTrack and st.stoppedT + dt or 0
    if not ev.stoppedOnTrack then st.requested = nil end
    if st.stoppedT >= R.fcy.escalateAfterS and not st.requested then
      st.requested = true
      return "escalate_sc"
    end
    st.clearT = ev.hazards and 0 or st.clearT + dt
    if st.clearT >= R.sc.clearForS then st.phase, st.t = "ending", 0; return "prepare_green" end
  elseif st.phase == "ending" and ev.hazards then
    st.phase, st.clearT = "active", 0
    return "remain"
  elseif st.phase == "ending" and st.t >= R.code60.greenCountdownS then
    st.phase = "none"
    return "green"
  end
  return nil
end

-- 4.5: over R.fcyKmh while the FCY is on.
function M.fcySpeeding(st, id, kmh, dt)
  return speeding(st, id, kmh, dt, R.fcyKmh, R.fcy.toleranceKmh, R.fcy.overForS, R.fcy.slowDownS)
end

-- Force-deploy the Safety Car (an FCY escalated to it, 4.12): skips the stopped-car timer.
function M.deploySC(st, leaderLap)
  if st.phase ~= "none" then return false end
  st.phase, st.deployLap, st.clearT, st.stoppedT = "deployed", leaderLap or 0, 0, 0
  return true
end

-- ── Rejoining from the pit lane under the Safety Car (NCR App.8 2.8) ──────────────────────────
-- A car may leave the pit lane only when the SC and its queue aren't about to pass or passing the pit exit.
-- queue: { spline, ... } of the SC and every car in the queue; exitSpline: where the pit lane meets the track.
-- -> true when the pit exit is clear (nothing within R.sc.pitExitBeforeM before it or R.sc.pitExitAfterM past it)
function M.pitExitClear(queue, exitSpline, L)
  if not exitSpline then return true end
  for _, sp in ipairs(queue) do
    local toExit = ((exitSpline - sp) % 1) * L          -- metres the car still has to go to the pit exit
    local past = ((sp - exitSpline) % 1) * L            -- metres it is past the pit exit
    if toExit <= R.sc.pitExitBeforeM or past <= R.sc.pitExitAfterM then return false end
  end
  return true
end

-- ── Waving cars past the Safety Car (NCR App.8 2.7) ──────────────────────────────────────────
-- Cars between the SC and the leader are waved past it and go round to the back of the queue. One step:
-- waving: id -> { t = s waved so far } (updated in place)
-- ctx: { L = track m, dt, sc = SC spline or nil (on track only), deployed = SC leading the field (not its
--   in-lap), active = an SC period is on, queueLead = first car behind the SC, leader = race leader,
--   cars = id -> { spline, inPit } }
-- -> started (id or nil), ended ({ ids }), any (true while a car is going by)
local function ahead(a, b, L) return ((b - a) % 1) * L end
function M.waveStep(waving, ctx)
  local W, L, started, ended = R.sc, ctx.L, nil, {}
  local q = ctx.queueLead
  if ctx.sc and ctx.deployed and q and q ~= ctx.leader and not waving[q] and ctx.cars[q]
      and ahead(ctx.cars[q].spline, ctx.sc, L) <= W.waveStartM then
    waving[q] = { t = 0 }
    started = q
  end
  local any = false
  for i, wv in pairs(waving) do
    local c = ctx.cars[i]
    wv.t = wv.t + (ctx.dt or 0)
    local past = (c and ctx.sc) and ahead(ctx.sc, c.spline, L) or 0      -- metres in front of the SC
    if not c or not ctx.sc or c.inPit or not ctx.active or wv.t >= W.waveMaxS
        or (past > 0 and past < L / 2 and past >= W.waveClearM) then
      waving[i] = nil
      ended[#ended + 1] = i
    else
      any = true
    end
  end
  return started, ended, any
end

return M
