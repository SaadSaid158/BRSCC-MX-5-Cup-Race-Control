-- ai.lua: makes AI cars obey race control. CSP API (see API_NOTES.md).
local R = require("rules")
local CX = require("compat")

local M = {}
local cars = {}   -- [i] = { limited=bool, entry=kmh, lastLevel=0, pitRequested=bool, parked=bool }

local function get(i)
  local c = cars[i]
  if not c then c = { limited = false, entry = 0, lastLevel = 0 }; cars[i] = c end
  return c
end

local function release(i, c)
  physics.setAITopSpeed(i, math.huge)
  physics.setAIThrottleLimit(i, 1)
  physics.setAICaution(i, 1)
  c.limited, c.caution, c.throttle = false, 1, 1
end

-- Safety Car queue (NCR App.8 2.6: line up within 5 car lengths). A speed cap only makes AC's AI lift, so a
-- switch between "catch up" and "match the car ahead" overshot and dropped back every corner (the concertina
-- seen in-game). Instead: the SC's own speed fed forward to every car, plus a correction on the gap to the car
-- ahead, aiming well inside the limit (R.sc.queue, OURS). gapM / aheadKmh: the car ahead; scKmh: the SC.
-- -> cap (km/h), throttleLimit (0..1)
function M.queueCap(gapM, aheadKmh, scKmh, catchUpKmh)
  local Q = R.sc.queue
  local catchUp = catchUpKmh or R.sc.catchUpKmh
  if not gapM then return catchUp, 1 end
  -- ease off early enough to arrive at the pace of the car ahead: a cap only makes the AI lift, so from full catch-up
  -- pace it needs about 300 m (late arrivals ran into the queue at Club: seen in-game 2026-12-23)
  local v = (aheadKmh or scKmh or R.sc.paceKmh) / 3.6
  local approach = math.sqrt(v * v + 2 * Q.approachMs2 * math.max(0, gapM - Q.targetM)) * 3.6
  if gapM > Q.catchUpFromM then return math.max(20, math.min(catchUp, approach)), 1 end
  local ref = math.min(scKmh or aheadKmh or R.sc.paceKmh, aheadKmh or math.huge)
  local cap = ref + Q.gainKmhPerM * (gapM - Q.targetM)
  cap = math.max(ref - Q.belowKmh, math.min(ref + Q.aboveKmh, cap))
  cap = math.max(math.min(cap, math.max(approach, ref - Q.belowKmh)), 20)
  -- far too close: off the throttle altogether so it doesn't run into the car ahead
  local thr = gapM < Q.tooCloseM and 0 or 1
  return cap, thr
end

-- ctx = { level = 0|1|2, hazardAheadM = number|nil, aheadGapM = number|nil, aheadKmh = number|nil,
--         giveBackKmh = number|nil (speed of the car it must let back past) }
function M.apply(i, car, ctx)
  local c = get(i)
  if c.parked then return end
  local A = R.aiYellow
  local cap = math.huge

  if ctx.level > 0 then
    if c.lastLevel == 0 then c.entry = math.max(car.speedKmh, 60) end
    if ctx.level == 1 then
      cap = math.max(A.singleMinKmh, c.entry * A.singleFactor)
    else
      cap = math.min(A.doubleMaxKmh, math.max(A.doubleMinKmh, c.entry * A.doubleFactor))
      if ctx.hazardAheadM and ctx.hazardAheadM < A.nearIncidentM then cap = math.min(cap, A.nearIncidentKmh) end
    end
    -- NCR App.8 1.7 e/f: no overtaking. Don't close on the car ahead inside the zone.
    -- Match (never undercut) its speed, or a queue slows a little more at every car.
    if ctx.aheadGapM and ctx.aheadGapM < A.followGapM and ctx.aheadKmh then
      cap = math.min(cap, math.max(ctx.aheadKmh, 20))
    end
  end
  c.lastLevel = ctx.level

  local thr = 1
  -- the Safety Car queue: its own controller (M.queueCap)
  if ctx.queueScKmh then
    local qcap, qthr = M.queueCap(ctx.aheadGapM, ctx.aheadKmh, ctx.queueScKmh, ctx.queueCatchUpKmh)
    cap, thr = math.min(cap, qcap), qthr
  -- a set pace (red flag, cool-down, Code 60 / FCY): never faster, and no overtaking: match the car
  -- ahead once within the follow gap
  elseif ctx.paceKmh then
    cap = math.min(cap, ctx.paceKmh)
    local fg = ctx.followGapM or A.followGapM
    if ctx.aheadGapM and ctx.aheadGapM < fg and ctx.aheadKmh then cap = math.min(cap, math.max(ctx.aheadKmh, 20)) end
  end

  if ctx.giveBackKmh then
    cap = math.min(cap, math.max(ctx.giveBackKmh * A.giveBackFactor, A.giveBackMinKmh))
  end

  c.cap = cap
  if cap < math.huge then
    physics.setAITopSpeed(i, cap)
    -- extra following distance only inside a yellow zone, and not in the SC queue; set back to 1 otherwise
    -- (it used to stay at 4 for a whole Safety Car period once a car had passed the incident's yellows,
    -- because the cap is never lifted under the SC)
    local caution = ((ctx.level > 0 and not ctx.queueScKmh) or ctx.spaced) and A.caution or 1   -- spaced: the cool-down lap
    if c.caution ~= caution then physics.setAICaution(i, caution); c.caution = caution end
    if c.throttle ~= thr then physics.setAIThrottleLimit(i, thr); c.throttle = thr end
    c.limited = true
  elseif c.limited then
    release(i, c)
  end
end

-- Current cap for the trace file (nil = not limited).
function M.capOf(i)
  local c = cars[i]
  return c and c.limited and c.cap or nil
end

-- Drive-through / stop-go / black / black-orange: send the AI to the pits.
function M.requestPit(i)
  local c = get(i)
  if not c.pitRequested then
    physics.setAIPitStopRequest(i, true)
    c.pitRequested = true
  end
end

function M.pitDone(i)
  local c = get(i)
  c.pitRequested = false
  physics.setAIPitStopRequest(i, false)   -- v0.1.1 bug: left on, so the car kept pitting
end

-- Pit guard (race only). BRSCC sprint races have no scheduled stops, so an AI car pits only when
-- race control sends it (penalty / black flag). Anything else is logged with the likely cause and
-- cancelled. ctx = { lapsLeft = n, rcWantsPit = bool, now = s }
-- Returns a diagnostic string the first time a car tries an unscheduled stop, else nil.
local function diag(car)
  local wear = 0
  pcall(function() for w = 0, 3 do wear = math.max(wear, car.wheels[w].tyreWear or 0) end end)
  local dmg = 0
  pcall(function() for z = 0, 3 do dmg = math.max(dmg, car.damage[z] or 0) end end)
  return ("fuel %.1f L (%.2f L/lap), engine life %.0f/1000, gearbox dmg %.2f, body dmg %.0f, tyre wear %.0f%%"):format(
    CX.get(car, "fuel", -1), CX.get(car, "fuelPerLap", -1), CX.get(car, "engineLifeLeft", -1),
    CX.get(car, "gearboxDamage", -1), dmg, wear * 100)
end
M.diag = diag

function M.pitGuard(i, car, ctx)
  local c = get(i)
  if ctx.rcWantsPit or c.pitRequested or c.parked then c.guardActive = false; return nil end
  local msg = nil
  -- Fuel: a real car starts with enough for the race. Only top up if AC under-fuelled the AI.
  local fpl = CX.get(car, "fuelPerLap", 0)            -- not in every CSP version: compat.lua
  -- AC's figure is 0 until the car has done a lap: use the track-length estimate until then (R.aiFallbackFuelLPerKm)
  if fpl <= 0 then fpl = ctx.fallbackFpl or 0 end
  local maxFuel, fuel = CX.get(car, "maxFuel", 0), CX.get(car, "fuel", 0)
  if fpl > 0 and maxFuel > 0 and ctx.lapsLeft then
    local need = fpl * (ctx.lapsLeft + 1.5)
    if fuel < need and (not c.fuelT or ctx.now - c.fuelT > 10) then
      c.fuelT = ctx.now
      physics.setCarFuel(i, math.min(maxFuel, need + fpl))
      if not c.fuelNoted then c.fuelNoted = true; msg = "under-fuelled by AC, topped up: " .. diag(car) end
    end
  end
  -- AC decides on a pit stop by itself from the 1 litre it starts a timed race with, once it knows the car's use (after a
  -- session restart), and topping up doesn't take that back: the field turned into the pits on lap 1 (seen in-game
  -- 2026-12-23, Silverstone). Its decision can't be read in CSP 0.2.11, so it's withdrawn every second.
  if not car.isInPitlane and (not c.noPitT or ctx.now - c.noPitT >= 1 or ctx.now < c.noPitT) then
    c.noPitT = ctx.now
    physics.setAIPitStopRequest(i, false)
  end
  if CX.get(car, "isRequestingPitStop", false) or (car.isInPitlane and not car.isInPit and not c.guardActive) then
    physics.setAIPitStopRequest(i, false)
    if not c.guardActive then
      c.guardActive = true
      msg = "unscheduled pit attempt cancelled: " .. diag(car)
    end
  elseif not car.isInPitlane then
    c.guardActive = false
  end
  -- Sitting in its box with no reason: ask it to leave.
  if car.isInPit and car.speedKmh < 1 then
    c.boxT = (c.boxT or 0) + (ctx.dt or 0)
    if c.boxT > 15 and not c.releaseTried then
      c.releaseTried = true
      physics.setAIPitStopRequest(i, false)
      physics.awakeCar(i)
      msg = "stuck in its pit box with no race-control reason - released: " .. diag(car)
    end
  else
    c.boxT, c.releaseTried = 0, false
  end
  return msg
end

-- Keep an AI car standing where it is, or let it go again. AC's forced-braking counter, never physics.setAINoInput: that
-- one can't be undone in CSP 0.2.11 (the car stays in neutral with the handbrake on: seen in-game 2026-12-23).
M.holdS = 1e5
function M.hold(i, on)
  if physics.setAIStopCounter then physics.setAIStopCounter(i, on and M.holdS or 0) end
end

-- Black flag (DSQ), or recovered by the marshals: once in its pit box, park it.
function M.parkIfInBox(i, car)
  local c = get(i)
  if c.parked then return true end
  if car.isInPit or (car.isInPitlane and car.speedKmh < 5) then   -- in its box, or stopped in the lane
    M.hold(i, true)
    c.parked = true
    return true
  end
  M.requestPit(i)
  return false
end

-- A session starts: every order a car may still have from the one before. They outlive a restart: the field turned into
-- the pits with no reason, the Safety Car steered into the pit wall and a car the marshals had parked stayed on the
-- grid (seen in-game 2026-12-23, Silverstone, after Restart Session and after a red flag's rerun).
-- Sent when the session starts and again at lights out: AC drops some of it while it is still restarting (a car told to
-- pull over drove along the edge into the pit wall). skip: the Safety Car, which has its own orders by then.
function M.freshStart(n, skip)
  for i = 0, n - 1 do
    if i ~= skip then CX.guard("freshStart", function()
      physics.setAIPitStopRequest(i, false)
      if physics.setGentleStop then physics.setGentleStop(i, false) end
      M.hold(i, false)
      if physics.setAISplineOffset then physics.setAISplineOffset(i, 0, false) end
      if physics.disableCarCollisions then physics.disableCarCollisions(i, false) end
      physics.setAITopSpeed(i, 1e9)
    end) end
  end
end

-- Give every car back to AC (session change / app unload).
function M.releaseAll()
  for i, c in pairs(cars) do
    if c.limited then release(i, c) end
    if c.parked then M.hold(i, false) end
  end
  cars = {}
end

return M
