-- rc_safetycar.lua: the Safety Car in races (REGS 2.12, NCR Ch.12 App.8 Art.2). CSP-facing: drives the SC car and
-- the field behind it. Moved out of brscc_race_control.lua unchanged (section "1e"); called once per frame.
-- E: the shared race-control state and helpers (G, say, name, isSC, ...), built by the main script.
local R = require("rules")
local S = require("sectors")
local D = require("detect")
local AI = require("ai")
local NT = require("neutral")
local RF = require("redflag")
local SR = require("sessionred")
local SP = require("startproc")
local SET = require("settings")
local LB = require("lightbar")
local CX = require("compat")
local TS = require("testscn")
local JSON = _G.JSON
local sim = ac.getSim()
local PE = require("pitexit")
local M = {}

-- Where it waits, as a real one does: the end of the pit lane (pitexit.lua), or false if the track's paths can't say.
local function waitAt(G)
  if G.scWaitAt == nil then
    G.scWaitAt = false
    CX.guard("scWaitAt", function()
      if not (physics.setCarPosition and physics.setCarVelocity and ac.getFolder and ac.FolderID and vec3) then return end
      for _, id in ipairs({ ac.FolderID.CurrentTrackLayout, ac.FolderID.CurrentTrack }) do
        local dir = ac.getFolder(id) .. "/ai/"
        if io.fileExists(dir .. "pit_lane.ai") and io.fileExists(dir .. "fast_lane.ai") then
          local line, pit = PE.parse(io.load(dir .. "fast_lane.ai")), PE.parse(io.load(dir .. "pit_lane.ai"))
          local function off(p)
            return math.abs(ac.worldCoordinateToTrack(vec3(p.x, p.y, p.z)).x) >= R.sc.exitAcross
          end
          local pos, look = PE.find(line, pit, R.sc.exitM, ac.worldCoordinateToTrack and off or nil)
          if pos then G.scWaitAt = { pos = pos, dir = look, entry = PE.entry(line, pit, R.sc.exitM) } end
          return
        end
      end
    end)
  end
  return G.scWaitAt
end

-- Its pit request, sent only when it changes.
local function pitRequest(G, sc, on)
  if (G.scPitReq or false) == on then return end
  G.scPitReq = on
  physics.setAIPitStopRequest(sc, on)
end

-- Held at the end of the pit lane under the AI braking counter (the AI stays in charge, so it can drive off again). It
-- never uses its box: once AC has a car in its box it pins it there, and in a timed race it sends it out with 1 litre,
-- so it stopped again for good, or drove for the racing line through the pit wall (seen in-game 2026-12-23,
-- Silverstone). Nothing can hit it until it's released.
local function park(G, sc, w)
  pitRequest(G, sc, false)
  -- AC takes the direction the car's tail points: given the direction of travel, it faced back up the pit lane and turned
  -- round through the run-off to join (seen in-game 2026-12-23)
  physics.setCarPosition(sc, vec3(w.pos.x, w.pos.y, w.pos.z), vec3(-w.dir.x, -w.dir.y, -w.dir.z))
  physics.setCarVelocity(sc, vec3(0, 0, 0))
  physics.setAIStopCounter(sc, R.sc.holdS)
  if physics.disableCarCollisions then CX.guard("scGhost", physics.disableCarCollisions, sc, true) end
  G.scParked, G.scBoxed, G.scStaging, G.scHoldT, G.scLaneT = true, false, nil, 0, 0
  G.scPlacedAt = G.clock
  G.scHeld = true                                   -- until it's released: also at the end of a Safety Car period
  if not G.scReplaced then ac.log("BRSCC RC: Safety Car held at the pit exit, ready") end
end

-- The hold doesn't take in the frame it's moved (it drove off into the field: seen in-game), so it's renewed until the
-- car stands still, and put back if it has crept away.
local function settle(G, sc, c, w, dt)
  if c.speedKmh < 1 then G.scMoveT = 0; return end
  G.scMoveT = (G.scMoveT or 0) + dt
  if G.scMoveT < 0.25 then return end
  G.scMoveT = 0
  physics.setAIStopCounter(sc, R.sc.holdS)
  local dx, dz = c.position.x - w.pos.x, c.position.z - w.pos.z
  if dx * dx + dz * dz > 16 then G.scReplaced = true; park(G, sc, w); G.scReplaced = nil end
end

function M.update(E, dt, snap, L, running)
  local G, say, name, isSC, writeReport, caseBRelaunch, meetingDir = E.G, E.say, E.name, E.isSC, E.writeReport, E.caseBRelaunch, E.meetingDir
  local neut = SET.get("neutralisation")
  local scnNote, scnRelease = E.scnNote, E.scnRelease
    -- 1e. Safety Car (REGS 2.12, NCR App.8 Art.2): a real car, the meeting's extra entry, parked in the pits
    -- until race control deploys it; the field queues behind it, no overtaking; lights off, green at the line.
    local sc = G.scIndex
    if G.kind == "race" and running and sc then
      CX.guard("safetyCar", function()
        local scCar = ac.getCar(sc)
        if not G.scState then
          -- Seen in-game: a car teleported while its lap count is still 0 (to its box, or placed on track)
          -- loses its AI for good; held in its box it never finishes AC's pit stop; held by a gentle stop in the
          -- pit lane, AC sweeps it back to its box and retires it after a few minutes. So the Safety Car does
          -- a delayed lap behind the field and an ordinary pit stop, then waits under the AI braking counter.
          -- Even in Code 60 a car already entered in race.ini needs to be taken out of the race.
          G.scState, G.scParked = NT.newSC(L, (waitAt(G) or {}).entry), false
          physics.setAITopSpeed(sc, R.sc.outLapKmh)
          pitRequest(G, sc, not waitAt(G))
          if scCar and scCar.lapCount == 0 and not scCar.isInPitlane then
            G.scStaging = 0
            physics.setAIStopCounter(sc, R.sc.staging.delayS)
            ac.log("BRSCC RC: Safety Car waiting for the field to clear")
          elseif scCar and not scCar.isInPitlane and waitAt(G) then
            G.scStaging = R.sc.staging.delayS                  -- the app was reloaded mid-race: straight back to its place
          end
          -- MX-5 cornering pace, not AC's 120% AI grip: it pulled away from the queue in every corner
          if physics.setExtraAIGrip then CX.guard("scGrip", physics.setExtraAIGrip, sc, R.sc.extraGrip) end
          -- lap 1 it drives round behind the racing field: nobody can hit it (only its own lap is invalidated)
          if physics.disableCarCollisions then CX.guard("scGhost", physics.disableCarCollisions, sc, true) end
        end
        -- never short of fuel: AC gives an AI car 1 litre in a timed race
        if scCar and CX.get(scCar, "maxFuel", 0) > 0 and CX.get(scCar, "fuel", math.huge) < R.sc.minFuelL then
          physics.setCarFuel(sc, math.min(CX.get(scCar, "maxFuel", 0), R.sc.fuelL))
        end
        local w0 = waitAt(G)
        if w0 and not G.scHeld and scCar then
          -- its lap behind the field is done (a car moved while its lap count is 0 loses its AI for good), or it has come
          -- in after a Safety Car period: to the pit exit, before it gets to its box
          G.scLaneT = (G.scPitReq and scCar.isInPitlane and scCar.lapCount >= 1) and (G.scLaneT or 0) + dt or 0
          if (G.scStaging and scCar.lapCount >= 1 and not scCar.isInPitlane and scCar.splinePosition < 0.5)
              or G.scLaneT >= R.sc.laneS then
            park(G, sc, w0)
          end
        end
        if G.scStaging and scCar then
          local cfg = R.sc.staging
          local prev = G.scStaging
          G.scStaging = prev + dt
          if scCar.isInPitlane then
            G.scStaging = nil
            physics.setAITopSpeed(sc, R.sc.outLapKmh)
            ac.log("BRSCC RC: Safety Car entered pit lane for staging")
          elseif G.scStaging >= cfg.delayS then
            if prev < cfg.delayS then
              physics.setAIStopCounter(sc, 0)
              physics.awakeCar(sc)
              if not w0 then physics.setAIPitStopRequest(sc, true) end
              ac.log("BRSCC RC: Safety Car following the field" .. (w0 and "" or " to the pits"))
            end
            local gap, speed
            for i, sn in pairs(snap) do
              if not sn.inPit and not sn.retired and not sn.finished and sn.speed >= cfg.minKmh
                  and not D.isHazard(G.det, i) then
                local m = S.ahead(scCar.splinePosition, sn.spline, L)
                if not gap or m < gap then gap, speed = m, sn.speed end
              end
            end
            physics.setAITopSpeed(sc, NT.stagingCap(gap, speed))
          end
        end
        if not w0 and not G.scParked and scCar then
          if scCar.isInPit then G.scBoxed = true end
          if G.scBoxed and not scCar.isInPit and scCar.isInPitlane and scCar.speedKmh > 5 then
            -- AC's own "wait after an incident" (forced braking): the AI stays in charge, so it can drive off
            -- again (a car held with no input never restarts; a gentle stop gets swept: both seen in-game)
            physics.setAIStopCounter(sc, R.sc.holdS); pitRequest(G, sc, false)
            G.scHoldT = 0
            G.scParked, G.scBoxed = true, false
            ac.log("BRSCC RC: Safety Car held in the pit lane, ready (lap " .. scCar.lapCount .. ")")
            if physics.disableCarCollisions then CX.guard("scGhost", physics.disableCarCollisions, sc, false) end
          end
        end
        -- keep the hold topped up while it waits
        if G.scHeld or (G.scParked and not G.scOut and not NT.scActive(G.scState)) then
          if w0 and scCar then settle(G, sc, scCar, w0, dt) end
          G.scHoldT = (G.scHoldT or 0) + dt
          if G.scHoldT > R.sc.holdS / 2 then G.scHoldT = 0; physics.setAIStopCounter(sc, R.sc.holdS) end
        end
        -- the Safety Car has come out onto the track: from then until the green the field runs behind it
        -- (only once released from the pit lane: on its staging lap it's on track too, but behind the field)
        if scCar and G.scParked and not G.scWait and NT.scActive(G.scState) and not scCar.isInPitlane
          and not G.scHeld and scCar.speedKmh > 20 then G.scOut = true end
        if not G.scOut then G.scJoined = nil elseif scCar.speedKmh >= R.sc.joinedKmh then G.scJoined = true end
        G.scOnTrack = G.scOut and NT.scActive(G.scState) or false
        -- where the Safety Car is for the field: on the track only (in the pit lane on its in-lap, the
        -- leader sets the pace, NCR App.8 2.11); and which car is first in the queue behind it
        G.scSpline = (scCar and G.scOnTrack and not scCar.isInPitlane and not G.scHeld) and scCar.splinePosition or nil
        G.scQueueLead = nil
        if G.scOnTrack then
          local best
          if G.scSpline then
            for i, sn in pairs(snap) do
              -- a stopped car, or the car the SC came out for, is not in the queue
              if not sn.inPit and not G.finished[i] and not sn.retired and sn.speed >= 5 and not D.isHazard(G.det, i) then
                local d = S.ahead(sn.spline, G.scSpline, L)
                if not best or d < best then best, G.scQueueLead = d, i end
              end
            end
            G.scLeadGap = best
          else                                       -- SC in the pit lane: the race leader leads the queue
            G.scQueueLead = G.scLeader and G.scLeader.id
          end
        end
        if G.red and NT.scActive(G.scState) then        -- a red flag replaces the Safety Car
          G.scState.phase, G.scOut, G.scDiag, G.scWait = "none", false, nil, nil
          G.scOnTrack, G.scSpline, G.restartLine = false, nil, nil
          if not G.scHeld then pitRequest(G, sc, true); G.scParked = false end
          -- back to the racing line: waved cars and the SC kept their side-offsets to the pits otherwise
          if physics.setAISplineOffset then
            for i in pairs(G.waving or {}) do CX.guard("waveEnd", physics.setAISplineOffset, i, 0, false) end
            CX.guard("waveSC", physics.setAISplineOffset, sc, 0, false)
            physics.setAITopSpeed(sc, R.sc.paceKmh)
          end
          G.waving, G.scWasWaving, G.goingRound = {}, nil, {}
        end
        -- the light bar: flashing from the order (NCR App.8 2.2, 2.3), off from lights-off (2.10). The Jaguar has a
        -- real bar (lightbar.lua); on any other car ac.highlightCar, AC's "fake light" on the body, stands in.
        local flash = G.scOut and G.scState and G.scState.phase == "deployed" or false
        if scCar and not LB.update(sc, flash, G.clock) and ac.highlightCar then
          local on = flash and math.floor(G.clock * R.sc.lightsHz * 2) % 2 == 0
          if on ~= G.scLightOn then
            CX.guard("scLights", ac.highlightCar, sc, on and rgb(1, 0.55, 0) or nil)
            G.scLightOn = on
          end
        end
        if neut == "code60" and not NT.scActive(G.scState) then return end
        if (SET.get("standingStart") and not G.startDone) or G.red then return end
        -- the leader the SC picks up: a car still racing (not in the pits, retired, stopped or the incident car):
        -- otherwise every car came up as "between the SC and the leader" and was waved by (review, 2026-12-02)
        local runners = {}
        for i, sn in pairs(snap) do
          runners[i] = { lap = sn.lap, spline = sn.spline, ok = not sn.inPit and not sn.retired and not D.isHazard(G.det, i) }
        end
        G.scLeader = G.scLeader or {}
        local leadI = NT.leader(G.scLeader, runners, dt)
        local leadS = leadI and snap[leadI].spline or 0
        local leadLap = leadI and snap[leadI].lap or 0
        local stopped, any = false, false
        for _, h in ipairs(G.hazards or {}) do any = true; if h.severity == 2 then stopped = true end end
        local crossed = G.scLeadLap ~= nil and leadLap > G.scLeadLap
        G.scLeadLap = leadLap

        -- NCR App.8 2.7: cars between the Safety Car and the leader are waved by. The SC keeps to one side and
        -- slows, the waved car takes the other side, passes, and goes round to join the back of the queue.
        local canWave = R.sc.waveBy and physics.setAISplineOffset ~= nil
        G.waving = G.waving or {}
        local anyWave = false
        if canWave then
          local started, ended
          local straight
          if ac.trackProgressToWorldCoordinate and G.scSpline then
            CX.guard("waveStraight", function()
              local function pos(t) local v = ac.trackProgressToWorldCoordinate(t); return v.x, v.z end
              if G.waveLen == nil then G.waveLen = NT.waveStraight(pos, L) or false end
              if G.waveLen then straight = NT.isStraight(pos, G.scSpline, G.waveLen, L) end
            end)
          end
          if not G.scOut then G.wavedBy = nil end
          started, ended, anyWave = NT.waveStep(G.waving, { L = L, dt = dt, sc = G.scSpline,
            deployed = G.scState and G.scState.phase == "deployed" and G.scJoined or false, active = NT.scActive(G.scState),
            queueLead = G.scQueueLead, leader = leadI, cars = snap, hazards = G.hazards, straight = straight, done = G.wavedBy })
          if started then say(("%s waved past the Safety Car to the back of the queue (NCR App.8 2.7)"):format(name(started))) end
          for _, i in ipairs(ended) do
            CX.guard("waveEnd", physics.setAISplineOffset, i, 0, false)
            if G.scSpline and snap[i] and S.ahead(G.scSpline, snap[i].spline, L) < L / 2 then     -- it got past
              G.wavedBy = G.wavedBy or {}; G.wavedBy[i] = true
            end
            G.goingRound = G.goingRound or {}; G.goingRound[i] = true     -- 2.7: reduced speed to the queue
          end
          -- the Safety Car keeps to the side it is already on, the waved car takes the other; AC's AI won't pass it otherwise
          -- (it sat 5 m behind and dropped back: seen in-game 2026-12-23). One side for the whole period.
          if started and not G.waveSide then
            G.waveSide = 1
            CX.guard("waveSide", function()
              if ac.worldCoordinateToTrack(scCar.position).x > 0 then G.waveSide = -1 end
            end)
          end
          for i in pairs(G.waving) do CX.guard("wave", physics.setAISplineOffset, i, R.sc.waveOffset * (G.waveSide or 1), true) end
        end
        if not G.scOut then G.waveSide = nil end
        if canWave and scCar and G.scJoined then
          CX.guard("waveSC", physics.setAISplineOffset, sc, anyWave and -R.sc.waveSideOffset * (G.waveSide or 1) or 0, anyWave)
          -- the pace while it waves a car by; afterwards the pace below takes over again (gathering or up to speed)
          if (G.scWasWaving or false) ~= anyWave then
            physics.setAITopSpeed(sc, anyWave and R.sc.waveKmh or R.sc.gatherKmh)
            G.scWasWaving = anyWave
          end
        end
        -- no Safety Car once the chequered flag is out (cars stopping on the cool-down lap aren't an incident)
        -- The Clerk can deploy at any time (NCR App.8 2.3: on the CoC's order, regardless of where the leader is).
        -- Before the car is ready (lap 1: still on its staging lap; or on its way back in), the boards go out
        -- at once and the car joins as soon as it's held in the pit lane (OURS: AC can't start it at pit exit).
        local cars = {}
        for i, sn in pairs(snap) do
          cars[i] = { spline = sn.spline, running = not sn.inPit and not sn.retired and not sn.finished and not D.isHazard(G.det, i) }
        end
        local linedUp = nil
        if G.scSpline then linedUp = NT.linedUp(cars, G.scSpline, L) end
        -- slow until the field is together, then up to pace (while a car is waved by, the wave-by sets it)
        if G.scOut and scCar and G.scState.phase == "deployed" and linedUp ~= nil and not anyWave then
          local v = linedUp and R.sc.paceKmh or R.sc.gatherKmh
          if G.scPace ~= v then G.scPace = v; physics.setAITopSpeed(sc, v) end
        else G.scPace = nil end
        local ev = NT.updateSC(G.scState, dt, { started = next(G.finished) == nil and not G.scOut,
          stoppedOnTrack = neut == "sc" and stopped, hazards = any,
          leaderLap = leadLap, leaderSpline = leadS, leaderCrossed = crossed,
          clerkDeploy = G.clerkSC == "deploy" or (G.escalateSC and stopped), clerkIn = G.clerkSC == "in",
          waitingForExit = not G.scOut, linedUp = linedUp,
          scSpline = G.scSpline, scOnTrack = G.scOut and scCar and not scCar.isInPitlane and not G.scHeld })
        if G.escalateSC and NT.scActive(G.scState) then G.escalateSC = nil end
        G.clerkSC = nil
        if ev == "deploy" then
          G.restartLine = nil
          -- The boards go out at once (no overtaking, slow down); the Safety Car itself waits in the pit lane
          -- until the race leader is about to come past, so it joins just ahead of the leader and picks it up,
          -- as a real Clerk times it (seen in-game: released at once, it joined mid-pack)
          local ready = G.scParked == true
          G.scWait = { t = 0, park = scCar and scCar.splinePosition or 0, preReady = not ready }
          say("SAFETY CAR deployed - no overtaking, close up behind it (NCR App.8 Art.2.6)", true)
          if not ready then ac.log("BRSCC RC: Safety Car deployed before it was ready - boards out, it joins from the pit lane once it's there") end
        end
        -- called on the last lap but not out yet when the flag falls: the race is over, so it stays in the pit lane
        if G.scWait and not G.scOut and next(G.finished) then
          G.scWait, G.scState.phase = nil, "none"
          ac.log("BRSCC RC: Safety Car stood down - the race has finished")
        end
        local w = G.scWait
        if w and w.preReady and G.scParked then
          -- now held in the pit lane: the normal wait for the leader starts here, and so does its time out
          w.preReady, w.t, w.park, w.rebase = false, 0, scCar and scCar.splinePosition or 0, true
          ac.log("BRSCC RC: Safety Car ready in the pit lane - waiting to join ahead of the leader")
        end
        if w and w.preReady and NT.scActive(G.scState) then
          w.t = w.t + dt                                -- still on its way: nothing to release yet
        elseif w and NT.scActive(G.scState) then
          w.t = w.t + dt
          -- its place is read once it stands there: in the frame it's put there AC still gives the old one, so it set off
          -- into the middle of the field (seen in-game 2026-12-23)
          local still = not G.scPlacedAt or G.clock - G.scPlacedAt >= 1
          if G.scHeld and still and scCar then w.park = scCar.splinePosition end
          -- metres the leader still has to cover to reach the Safety Car's place alongside the track
          local toSC = leadI and S.ahead(leadS, w.park, L) or 0
          -- with wave-bys the SC goes at once and the cars ahead of the leader are waved past (App.8 2.7)
          local go
          if canWave and R.sc.releaseAtOnce then go = NT.canJoin(cars, w.park, L) else go = toSC <= R.sc.releaseLeadM end
          if (go and still) or w.t >= R.sc.releaseMaxS then
            -- AI back on, the forced braking hold ended
            G.scHeld = false
            physics.setAINoInput(sc, false); pitRequest(G, sc, false)
            physics.awakeCar(sc); physics.setAIStopCounter(sc, 0)
            physics.setAITopSpeed(sc, R.sc.paceKmh)
            if w0 and physics.disableCarCollisions then CX.guard("scGhost", physics.disableCarCollisions, sc, false) end
            -- deployed before it was ready: count its laps out from now (2.9: until the field is behind it)
            if w.rebase then G.scState.deployLap, G.scState.deploySpline = leadLap or 0, leadS or 0 end
            G.scParked, G.scWait = true, nil        -- out on track now; only a new pit request parks it again
            G.scDiag = { t = 0, next = 0, placed = false }
            ac.log(("BRSCC RC: Safety Car released %s (%s, %.0f m away, waited %.0f s)")
              :format((canWave and R.sc.releaseAtOnce) and "on the order (NCR App.8 2.3), any cars before the leader to be waved by" or "to pick up the leader",
                leadI and name(leadI) or "?", toSC, w.t))
          end
        elseif w then G.scWait = nil end
        if ev == "lights_off" then
          pitRequest(G, sc, true)      -- in at the end of this lap (NCR App.8 2.11)
          physics.setAITopSpeed(sc, R.sc.paceKmh)
          say("Safety Car lights off - in this lap; the leader sets the pace (NCR App.8 Art.2.10-2.11)", true)
        elseif ev == "green" then
          -- it went in on its in-lap (a pit request, never a teleport); racing from the line
          if not G.scHeld then pitRequest(G, sc, true); G.scParked = false end
          physics.setAITopSpeed(sc, R.sc.paceKmh)
          G.scOut, G.scDiag = false, nil
          G.scOnTrack, G.scSpline, G.restartLine = false, nil, {}
          for id, sn in pairs(snap) do
            local prev = G.prev and G.prev[id]
            if id ~= leadI and not sn.inPit and not sn.retired and not sn.finished and not (prev and sn.lap > prev.lap) then
              G.restartLine[id] = sn.lap
            end
          end
          if physics.setAISplineOffset then
            for i in pairs(G.waving or {}) do CX.guard("waveEnd", physics.setAISplineOffset, i, 0, false) end
            CX.guard("waveSC", physics.setAISplineOffset, sc, 0, false)
          end
          G.waving, G.scWasWaving, G.goingRound = {}, nil, {}
          say("Green flag - racing resumes once past the control line (NCR App.8 Art.2.12)", true)
        end
        -- after a deploy: log what the Safety Car is doing (placing it on track kills its AI: seen in-game)
        local dg = G.scDiag
        if dg and scCar then
          dg.t = dg.t + dt
          if dg.t >= dg.next and dg.t <= 30 then
            dg.next = dg.next + 3
            local okx, tx = pcall(function() return ac.worldCoordinateToTrack(scCar.position).x end)
            local w0 = waitAt(G)
            local facing = w0 and (scCar.look.x * w0.dir.x + scCar.look.z * w0.dir.z) or 0
            ac.log(("BRSCC RC: SC diag facing=%.2f across=%.2f wheelsOut=%s t=%.0f inPit=%s pitlane=%s speed=%.0f retired=%s lap=%d spline=%.3f"):format(facing, okx and tx or 0,
              tostring(CX.get(scCar, "wheelsOutside", "?")), dg.t,
              tostring(scCar.isInPit), tostring(scCar.isInPitlane), scCar.speedKmh, tostring(scCar.isRetired),
              scCar.lapCount, scCar.splinePosition))
          end
          -- still not moving: wake it again every 3 s (logged)
          if not G.scOut and scCar.speedKmh < 1 and dg.t >= (dg.retry or 3) then
            dg.retry = (dg.retry or 3) + 3
            physics.setAINoInput(sc, false); physics.awakeCar(sc); physics.setAIStopCounter(sc, 0)
            ac.log("BRSCC RC: Safety Car not moving - woken again")
          end
          if dg.t > 31 then G.scDiag = nil end
        end
        -- test scenario: my car stopped on track is "recovered" once the Safety Car has been out a while
        local rc = G.scn and G.scn.recover
        if rc and NT.scActive(G.scState) then
          rc.t = rc.t + dt
          if rc.t >= TS.recoverAfterS then
            scnRelease(rc.i)
            G.scn.recover = nil
            scnNote(name(rc.i) .. " recovered (released) under the Safety Car")
          end
        end
      end)
    end

end

return M
