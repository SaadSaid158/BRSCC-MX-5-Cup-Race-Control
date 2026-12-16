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
local CX = require("compat")
local TS = require("testscn")
local JSON = _G.JSON
local sim = ac.getSim()
local M = {}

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
          G.scState, G.scParked = NT.newSC(L), false
          physics.setAITopSpeed(sc, R.sc.outLapKmh)
          physics.setAIPitStopRequest(sc, true)
          if scCar and scCar.lapCount == 0 and not scCar.isInPitlane then
            G.scStaging = 0
            physics.setAIStopCounter(sc, R.sc.staging.delayS)
            ac.log("BRSCC RC: Safety Car waiting for the field to clear")
          end
          -- MX-5 cornering pace, not AC's 120% AI grip: it pulled away from the queue in every corner
          if physics.setExtraAIGrip then CX.guard("scGrip", physics.setExtraAIGrip, sc, R.sc.extraGrip) end
          -- lap 1 it drives round behind the racing field: nobody can hit it (only its own lap is invalidated)
          if physics.disableCarCollisions then CX.guard("scGhost", physics.disableCarCollisions, sc, true) end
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
              physics.setAIPitStopRequest(sc, true)
              ac.log("BRSCC RC: Safety Car following the field to the pits")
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
        if not G.scParked and scCar then
          if scCar.isInPit then G.scBoxed = true end
          if G.scBoxed and not scCar.isInPit and scCar.isInPitlane and scCar.speedKmh > 5 then
            -- AC's own "wait after an incident" (forced braking): the AI stays in charge, so it can drive off
            -- again (a car held with no input never restarts; a gentle stop gets swept: both seen in-game)
            physics.setAIStopCounter(sc, R.sc.holdS); physics.setAIPitStopRequest(sc, false)
            G.scHoldT = 0
            G.scParked, G.scBoxed = true, false
            ac.log("BRSCC RC: Safety Car held in the pit lane, ready (lap " .. scCar.lapCount .. ")")
            if physics.disableCarCollisions then CX.guard("scGhost", physics.disableCarCollisions, sc, false) end
          end
        end
        -- keep the hold topped up while it waits
        if G.scParked and not G.scOut and not NT.scActive(G.scState) then
          G.scHoldT = (G.scHoldT or 0) + dt
          if G.scHoldT > R.sc.holdS / 2 then G.scHoldT = 0; physics.setAIStopCounter(sc, R.sc.holdS) end
        end
        -- the Safety Car has come out onto the track: from then until the green the field runs behind it
        -- (only once released from the pit lane: on its staging lap it's on track too, but behind the field)
        if scCar and G.scParked and not G.scWait and NT.scActive(G.scState) and not scCar.isInPitlane
          and scCar.speedKmh > 20 then G.scOut = true end
        G.scOnTrack = G.scOut and NT.scActive(G.scState) or false
        -- where the Safety Car is for the field: on the track only (in the pit lane on its in-lap, the
        -- leader sets the pace, NCR App.8 2.11); and which car is first in the queue behind it
        G.scSpline = (scCar and G.scOnTrack and not scCar.isInPitlane) and scCar.splinePosition or nil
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
          else                                       -- SC in the pit lane: the race leader leads the queue
            for i, sn in pairs(snap) do
              if not sn.inPit and (not best or sn.lap + sn.spline > best) then best, G.scQueueLead = sn.lap + sn.spline, i end
            end
          end
        end
        if G.red and NT.scActive(G.scState) then        -- a red flag replaces the Safety Car
          G.scState.phase, G.scOut, G.scDiag, G.scWait = "none", false, nil, nil
          G.scOnTrack, G.scSpline, G.restartLine = false, nil, nil
          physics.setAIPitStopRequest(sc, true); G.scParked = false
          -- back to the racing line: waved cars and the SC kept their side-offsets to the pits otherwise
          if physics.setAISplineOffset then
            for i in pairs(G.waving or {}) do CX.guard("waveEnd", physics.setAISplineOffset, i, 0, false) end
            CX.guard("waveSC", physics.setAISplineOffset, sc, 0, false)
            physics.setAITopSpeed(sc, R.sc.paceKmh)
          end
          G.waving, G.scWasWaving, G.goingRound = {}, nil, {}
        end
        -- the light bar: flashing while the SC leads, off from lights-off (NCR App.8 2.10). ac.highlightCar is
        -- AC's "fake light" on the car body; a real light bar needs the SC car model (Jaguar XF) later.
        if ac.highlightCar and scCar then
          local on = G.scOut and G.scState and G.scState.phase == "deployed"
            and math.floor(G.clock * R.sc.lightsHz * 2) % 2 == 0
          if on ~= G.scLightOn then
            CX.guard("scLights", ac.highlightCar, sc, on and rgb(1, 0.55, 0) or nil)
            G.scLightOn = on
          end
        end
        if neut == "code60" and not NT.scActive(G.scState) then return end
        if (SET.get("standingStart") and not G.startDone) or G.red then return end
        -- the leader the SC picks up: a car still racing (not in the pits, retired, stopped or the incident car):
        -- otherwise every car came up as "between the SC and the leader" and was waved by (review, 2026-12-02)
        local lead, leadI, leadS = -1, nil, 0
        for i, sn in pairs(snap) do
          if not sn.inPit and not sn.retired and not D.isHazard(G.det, i) and sn.lap + sn.spline > lead then
            lead, leadI, leadS = sn.lap + sn.spline, i, sn.spline
          end
        end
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
          started, ended, anyWave = NT.waveStep(G.waving, { L = L, dt = dt, sc = G.scSpline,
            deployed = G.scState and G.scState.phase == "deployed", active = NT.scActive(G.scState),
            queueLead = G.scQueueLead, leader = leadI, cars = snap })
          if started then say(("%s waved past the Safety Car to the back of the queue (NCR App.8 2.7)"):format(name(started))) end
          for _, i in ipairs(ended) do
            CX.guard("waveEnd", physics.setAISplineOffset, i, 0, false)
            G.goingRound = G.goingRound or {}; G.goingRound[i] = true     -- 2.7: reduced speed to the queue
          end
          for i in pairs(G.waving) do CX.guard("wave", physics.setAISplineOffset, i, R.sc.waveOffset, true) end
        end
        if canWave and scCar and G.scOut then
          CX.guard("waveSC", physics.setAISplineOffset, sc, anyWave and -R.sc.waveOffset or 0, anyWave)
          if G.scWasWaving ~= anyWave then
            physics.setAITopSpeed(sc, anyWave and R.sc.waveKmh or R.sc.paceKmh)
            G.scWasWaving = anyWave
          end
        end
        -- no Safety Car once the chequered flag is out (cars stopping on the cool-down lap aren't an incident)
        -- The Clerk can deploy at any time (NCR App.8 2.3: on the CoC's order, regardless of where the leader is).
        -- Before the car is ready (lap 1: still on its staging lap; or on its way back in), the boards go out
        -- at once and the car joins as soon as it's held in the pit lane (OURS: AC can't start it at pit exit).
        local ev = NT.updateSC(G.scState, dt, { started = next(G.finished) == nil and not G.scOut,
          stoppedOnTrack = neut == "sc" and stopped, hazards = any,
          leaderLap = leadLap, leaderSpline = leadS, leaderCrossed = crossed,
          clerkDeploy = G.clerkSC == "deploy" or (G.escalateSC and stopped), clerkIn = G.clerkSC == "in",
          waitingForExit = not G.scOut })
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
          -- metres the leader still has to cover to reach the Safety Car's place alongside the track
          local toSC = leadI and S.ahead(leadS, w.park, L) or 0
          -- with wave-bys the SC goes at once and the cars ahead of the leader are waved past (App.8 2.7)
          if (canWave and R.sc.releaseAtOnce) or toSC <= R.sc.releaseLeadM or w.t >= R.sc.releaseMaxS then
            -- AI back on, the forced braking hold ended
            physics.setAINoInput(sc, false); physics.setAIPitStopRequest(sc, false)
            physics.awakeCar(sc); physics.setAIStopCounter(sc, 0)
            physics.setAITopSpeed(sc, R.sc.paceKmh)
            -- deployed before it was ready: count its laps out from now (2.9: until the field is behind it)
            if w.rebase then G.scState.deployLap, G.scState.deploySpline = leadLap or 0, leadS or 0 end
            G.scParked, G.scWait = true, nil        -- out on track now; only a new pit request parks it again
            G.scDiag = { t = 0, next = 0, placed = false }
            ac.log(("BRSCC RC: Safety Car released %s (%s, %.0f m away, waited %.0f s)")
              :format((canWave and R.sc.releaseAtOnce) and "at once, cars ahead of the leader to be waved by" or "to pick up the leader",
                leadI and name(leadI) or "?", toSC, w.t))
          end
        elseif w then G.scWait = nil end
        if ev == "lights_off" then
          physics.setAIPitStopRequest(sc, true)      -- in at the end of this lap (NCR App.8 2.11)
          say("Safety Car lights off - in this lap; the leader sets the pace (NCR App.8 Art.2.10-2.11)", true)
        elseif ev == "green" then
          -- it went in on its in-lap (a pit request, never a teleport); racing from the line
          physics.setAIPitStopRequest(sc, true); physics.setAITopSpeed(sc, R.sc.paceKmh)
          G.scParked, G.scOut, G.scDiag = false, false, nil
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
            ac.log(("BRSCC RC: SC diag t=%.0f inPit=%s pitlane=%s speed=%.0f retired=%s lap=%d spline=%.3f"):format(dg.t,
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
