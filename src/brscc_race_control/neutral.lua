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

-- pitEntry: where the pit lane begins, as a fraction of the lap (pitexit.lua), or nil if not known
function M.newSC(trackLengthM, pitEntry)
  return { phase = "none", stoppedT = 0, clearT = 0, deployLap = nil,
    pitEntry = pitEntry, lightsOffBefore = R.scLightsOffLapFraction(trackLengthM or 0),
    lightsOffAt = 1 - R.scLightsOffLapFraction(trackLengthM or 0),   -- 2.10: lap fraction where lights go off
    greenRacing = false }
end

-- ev: { started = bool (race is under way), stoppedOnTrack = bool (a car stopped ON the track: double
--       yellow), hazards = bool (any hazard), leaderLap = int, leaderSpline = 0..1, leaderCrossed = bool,
--       clerkDeploy / clerkIn = bool (Race Control panel: deploy now / bring it in this lap) }
-- Returns an event or nil: "deploy" | "lights_off" | "green".
-- The place to turn the lights off (2.10: at least a quarter, on a short circuit half, of a lap before it pits). Counted
-- from the pit entry: at Silverstone that is 660 m before the line, and counted from the line it was past its own pit
-- entry by then and led the field round for another lap under green (seen in-game 2026-12-23).
function M.lightsOffPoint(st, scSpline, leaderSpline)
  if st.pitEntry and scSpline then
    local before = (st.pitEntry - scSpline) % 1
    return before >= st.lightsOffBefore and before <= st.lightsOffBefore + R.sc.lightsWindow
  end
  return (leaderSpline or 0) >= st.lightsOffAt
end

-- Are most of the cars lined up behind the Safety Car (NCR App.8 2.9)? cars: { [id] = { spline=, running=bool } }.
-- Counted back from the Safety Car, stopping at the first big gap.
function M.linedUp(cars, scSpline, L)
  local d = {}
  for _, c in pairs(cars) do if c.running then d[#d + 1] = ((scSpline - c.spline) % 1) * L end end
  if #d == 0 then return true end
  table.sort(d)
  local n, prev = 0, 0
  for _, m in ipairs(d) do
    if m - prev > R.sc.linedUpGapM then break end
    n, prev = n + 1, m
  end
  return n >= R.sc.linedUpShare * #d
end

-- The race leader for the Safety Car: st keeps the last one ({ id, new, t }), cars = id -> { lap, spline, ok }. At the
-- line AC resets a car's position a moment before its lap count goes up, so the leader looked nearly a lap down and
-- was waved past, and everyone after him (seen in-game 2026-12-23, Silverstone): a change has to last R.sc.leaderS.
function M.leader(st, cars, dt)
  local best, id = -1, nil
  for i, c in pairs(cars) do
    if c.ok and c.lap + c.spline > best then best, id = c.lap + c.spline, i end
  end
  if id == st.id then st.new, st.t = nil, 0; return id end
  if not st.id or not (cars[st.id] and cars[st.id].ok) then st.id, st.new, st.t = id, nil, 0; return id end
  if st.new ~= id then st.new, st.t = id, 0 end
  st.t = st.t + dt
  if st.t >= R.sc.leaderS then st.id, st.new, st.t = id, nil, 0 end
  return st.id
end

-- Is there a gap for the Safety Car to join at spline `at`? Only traffic counts, never where the leader is (App.8 2.3).
function M.canJoin(cars, at, L)
  for _, c in pairs(cars) do
    if c.running and (((at - c.spline) % 1) * L < R.sc.joinClearM or ((c.spline - at) % 1) * L < R.sc.joinAheadM) then
      return false
    end
  end
  return true
end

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
    if not ev.waitingForExit and (ev.clerkIn or (lapsOut >= R.sc.minLaps and (ev.linedUp ~= false or lapsOut >= R.sc.maxWaitLaps) and st.clearT >= R.sc.clearForS and M.lightsOffPoint(st, ev.scSpline, ev.leaderSpline))) then
      st.phase = "in_lap"
      return "lights_off"
    end
  elseif st.phase == "in_lap" then
    -- 2.12: green at the line as it enters the pits; never with it still on the track ahead of them
    if ev.leaderCrossed and not ev.scOnTrack then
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

-- Is the track straight for lenM from spline s? pos(t) -> x, z at a lap fraction.
function M.isStraight(pos, s, lenM, L)
  local first
  local x0, z0 = pos(s % 1)
  for k = 1, 5 do
    local x, z = pos((s + lenM * k / 5 / L) % 1)
    local h = math.atan2(z - z0, x - x0)
    first = first or h
    local d = math.abs((h - first + math.pi) % (2 * math.pi) - math.pi)
    if math.deg(d) > R.sc.waveBendDeg then return false end
    x0, z0 = x, z
  end
  return true
end

-- The longest of the wanted straights this circuit has (R.sc.waveStraights), or nil.
function M.waveStraight(pos, L)
  for _, len in ipairs(R.sc.waveStraights) do
    for k = 0, 199 do if M.isStraight(pos, k / 200, len, L) then return len end end
  end
  return nil
end

function M.waveStep(waving, ctx)
  local W, L, started, ended = R.sc, ctx.L, nil, {}
  local q = ctx.queueLead
  local near = false                                  -- an incident just ahead of the Safety Car: they stay behind it
  for _, h in ipairs(ctx.hazards or {}) do
    if ctx.sc and ahead(ctx.sc, h.spline, L) <= W.waveIncidentM then near = true end
  end
  -- ctx.straight = false: not in or before a bend (a car sent wide in one went off: seen in-game 2026-12-23);
  -- ctx.done: cars already waved by this period
  if ctx.sc and ctx.deployed and not near and ctx.straight ~= false and not (ctx.done and ctx.done[q]) and q and q ~= ctx.leader and not waving[q] and ctx.cars[q]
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
