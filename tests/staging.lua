-- Run from the repository root with luajit tests/staging.lua. Simulated CSP transitions only.
package.path = "src/brscc_race_control/?.lua;" .. package.path
local R, SET, CX = require("rules"), require("settings"), require("compat")
SET.load()
local sc, hold, cap, pit, ghost, wakes
ac = { getSim = function() return {} end, getCar = function(i) assert(i == 1); return sc end, log = print }
physics = {
  setAITopSpeed = function(i, v) assert(i == 1); cap = v end,
  setAIPitStopRequest = function(i, v) assert(i == 1); pit = v end,
  setAIStopCounter = function(i, v) assert(i == 1); hold = v end,
  setAINoInput = function(i, v) assert(i == 1 and not v) end,
  awakeCar = function(i) assert(i == 1); wakes = wakes + 1 end,
  disableCarCollisions = function(i, v) assert(i == 1); ghost = v end
}
local SC = require("rc_safetycar")
for _, mode in ipairs({"sc", "fcy", "code60"}) do
  SET.set("neutralisation", mode)
  local g = {kind="race", scIndex=1, clock=0, startDone=true, det=require("detect").new(), finished={}}
  local env = {G=g, name=tostring, say=function() end}
  local pack = {[0]={spline=0.01, lap=1, speed=60}}
  sc = {lapCount=0, splinePosition=0.99, speedKmh=0, isInPit=false, isInPitlane=false, isRetired=false}
  wakes, hold, cap, pit, ghost = 0, nil, nil, nil, nil
  local function tick(dt)
    g.clock = g.clock + dt
    SC.update(env, dt, pack, 1000, true)
    assert(not CX.errorOrder[1], CX.errorOrder[1])
  end
  tick(0.1)
  assert(ghost and pit and hold == R.sc.staging.delayS)
  tick(R.sc.staging.delayS - 0.2)
  assert(wakes == 0)
  tick(0.2)
  assert(wakes == 1 and hold == 0 and cap < pack[0].speed and pit)
  pack[0].speed = 0
  tick(0.1)
  assert(cap == R.sc.outLapKmh)
  pack[0].speed = 90
  sc.isInPitlane, sc.isInPit, sc.lapCount = true, true, 1
  tick(1)
  assert(not g.scParked and not g.scStaging)
  sc.isInPit, sc.speedKmh = false, 10
  tick(0.1)
  assert(g.scParked and not ghost and not pit and hold == R.sc.holdS)
  hold = nil
  tick(R.sc.holdS)
  assert(hold == R.sc.holdS)
  if mode == "code60" then
    g.hazards = {{severity=2}}
    tick(120)
    assert(g.scState.phase == "none" and wakes == 1)
  else
    pack[0].spline = 0.87 -- leader approaching the pit exit
    if mode == "fcy" then g.hazards = {{severity=2}}; g.escalateSC = true else g.clerkSC = "deploy" end
    tick(0.1)
    assert(g.scState.phase == "deployed" and hold == 0 and wakes == 2)
    sc.isInPitlane, sc.speedKmh = false, 90
    tick(0.1)
    assert(g.scOut and g.scOnTrack)
    g.clerkSC = "in"
    tick(0.1)
    assert(g.scState.phase == "in_lap" and pit)
    pack[0].lap, sc.isInPitlane = 2, true
    tick(0.1)
    assert(g.scState.phase == "none" and not g.scDiag and not g.scParked)
    sc.isInPit = true
    tick(1)
    sc.isInPit = false
    tick(1)
    assert(g.scParked and hold == R.sc.holdS and wakes == 2)
  end
  print(mode .. " staging passed")
end

-- An incident before the Safety Car is ready (lap 1, still on its staging lap): the Clerk can deploy at once
-- (NCR App.8 2.3). The boards go out straight away; the car joins only after it's held in the pit lane, and it
-- never counts as "out" while it's still circulating behind the field.
do
  SET.set("neutralisation", "sc")
  local g = {kind="race", scIndex=1, clock=0, startDone=true, det=require("detect").new(), finished={}}
  local env = {G=g, name=tostring, say=function() end}
  local pack = {[0]={spline=0.30, lap=1, speed=120}}
  sc = {lapCount=0, splinePosition=0.20, speedKmh=0, isInPit=false, isInPitlane=false, isRetired=false}
  wakes, hold, cap, pit, ghost = 0, nil, nil, nil, nil
  local function tick(dt)
    g.clock = g.clock + dt
    SC.update(env, dt, pack, 1000, true)
    assert(not CX.errorOrder[1], CX.errorOrder[1])
  end
  tick(0.1); tick(R.sc.staging.delayS)            -- staging lap under way, on track behind the field
  sc.speedKmh = 100
  assert(not g.scParked)
  g.clerkSC = "deploy"
  tick(0.1)
  assert(g.scState.phase == "deployed", "deploy refused before ready")
  assert(g.scWait and g.scWait.preReady)
  tick(0.1)
  assert(not g.scOut and not g.scOnTrack, "staging car taken as the Safety Car out on track")
  tick(R.sc.releaseMaxS + 5)                        -- its time out must not run before it's ready
  assert(not g.scOut and g.scWait and g.scWait.preReady and wakes == 1, "released before ready")
  -- reaches the pit lane and is held there
  sc.isInPitlane, sc.isInPit, sc.lapCount, sc.speedKmh, sc.splinePosition = true, true, 1, 0, 0.95
  tick(1)
  sc.isInPit, sc.speedKmh = false, 10
  tick(0.1)
  assert(g.scParked and g.scWait and not g.scWait.preReady, "not ready once held")
  pack[0].lap, pack[0].spline = 2, 0.87              -- leader coming up to its place
  tick(0.1)
  assert(not g.scWait and wakes == 2, "not released for the leader")
  assert(g.scState.deployLap == 2, "laps out not counted from the release")
  sc.isInPitlane, sc.speedKmh = false, 90
  tick(0.1)
  assert(g.scOut and g.scOnTrack)
  print("deploy before ready passed")
end

-- Called on the last lap but still in the pit lane when the chequered flag falls: it stays there.
do
  SET.set("neutralisation", "sc")
  local g = {kind="race", scIndex=1, clock=0, startDone=true, det=require("detect").new(), finished={}}
  local env = {G=g, name=tostring, say=function() end}
  local pack = {[0]={spline=0.30, lap=1, speed=120}}
  sc = {lapCount=0, splinePosition=0.20, speedKmh=0, isInPit=false, isInPitlane=false, isRetired=false}
  wakes, hold, cap, pit, ghost = 0, nil, nil, nil, nil
  local function tick(dt)
    g.clock = g.clock + dt
    SC.update(env, dt, pack, 1000, true)
    assert(not CX.errorOrder[1], CX.errorOrder[1])
  end
  tick(0.1); tick(R.sc.staging.delayS)
  sc.speedKmh = 100
  g.clerkSC = "deploy"
  tick(0.1)
  assert(g.scState.phase == "deployed" and g.scWait)
  g.finished[0] = 60000                             -- the winner takes the flag
  tick(0.1)
  assert(not g.scWait and g.scState.phase == "none", "still called after the flag")
  sc.isInPitlane, sc.isInPit, sc.lapCount, sc.speedKmh, sc.splinePosition = true, true, 1, 0, 0.95
  tick(1)
  sc.isInPit, sc.speedKmh = false, 10
  tick(0.1); tick(R.sc.releaseMaxS + 5)
  assert(wakes <= 1 and not g.scOut, "sent out after the flag")
  print("no Safety Car after the flag passed")
end
