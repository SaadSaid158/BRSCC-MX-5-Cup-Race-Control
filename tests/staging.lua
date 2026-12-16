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
