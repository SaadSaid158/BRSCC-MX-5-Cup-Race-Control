-- rc_redflag.lua: red flags (REGS 2.6, NCR Ch.12 App.6 Art.9). CSP-facing: stops and holds cars. Moved out of
-- brscc_race_control.lua unchanged: M.race (section "1a": Case A / B / C) and M.session (section "1h":
-- practice / qualifying, back to the pit lane). Called once per frame.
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

function M.race(E, dt, snap, L, running)
  local G, say, name, isSC, writeReport, caseBRelaunch, meetingDir = E.G, E.say, E.name, E.isSC, E.writeReport, E.caseBRelaunch, E.meetingDir
    -- 1a. red flag (REGS 2.6, NCR App.6 Art.9): red at every post, the field slows and stops on the grid
    -- (parc ferme), then Case A (restart, original grid), B (restart, order one lap before the red) or C
    -- (results declared one lap before the red).
    if G.kind == "race" and running and not G.finished[0] then
      CX.guard("red", function()
        -- G.slots: each car's grid spot, captured before the start
        if not G.red then
          if G.start and not G.startDone then return end   -- the start procedure is running: cars are meant to be still
          local stopped = 0
          for _, h in ipairs(G.hazards or {}) do if h.severity == 2 then stopped = stopped + 1 end end
          G.redT = (stopped >= R.redFlag.autoStoppedCars) and (G.redT or 0) + dt or 0
          if G.redT >= R.redFlag.autoAfterS then G.redRequest = ("%d cars stopped on the circuit"):format(stopped) end
          if G.redRequest then
            local lead = 0
            for _, sn in pairs(snap) do lead = math.max(lead, sn.lap - (G.lapOffset or 0)) end
            G.red = { leaderLaps = lead, held = {}, lapAt = {}, t = 0, running = {}, timeLeftS = math.max(0, (sim.sessionTimeLeft or 0) - (G.overMs or 0)) / 1000 }
            for i, sn in pairs(snap) do G.red.lapAt[i] = ac.getCar(i).lapCount end
            for i, sn in pairs(snap) do G.red.running[i] = not sn.retired and not (G.out and G.out[i]) and sn.speed > 5 end
            G.nst, G.neutralKmh, G.nStopT = nil, nil, 0      -- a red flag ends any Code 60 / FCY (seen in-game: it ran on into the restart)
            say("RED FLAG - " .. G.redRequest .. ". Slow down, no overtaking, return to the grid (REGS 2.6.1)", true)
            G.redRequest = nil
          end
          return
        end
        local red = G.red
        if red.decided then return end
        red.t = red.t + dt
        local all = true
        for i, sn in pairs(snap) do
          local car = ac.getCar(i)
          if not red.held[i] and not sn.inPit and not sn.retired then
            -- it has driven back to the grid (REGS 2.6.1): over the line since the red was shown. Any earlier crossing used
            -- to count, so from lap 2 the whole field was put on the grid the moment the red came out (seen 2026-12-23)
            -- or slowed down and into the grid area: cars already on their slots blocked the way to the line for the rest
            if car.lapCount > (red.lapAt[i] or 0)
              or ((1 - sn.spline) * L <= R.redFlag.gridZoneM and sn.speed <= R.redFlag.slowKmh + 10) then
              physics.teleportCarTo(i, "START")              -- stops on the grid, held (parc ferme)
              physics.setGentleStop(i, true)
              red.held[i] = true
            else all = false end
          end
        end
        if not all and red.t < math.max(R.redFlag.gridWaitS, L / (R.redFlag.slowKmh / 3.6) * R.redFlag.gridWaitLaps) then return end
        red.decided = true
        local sess = ac.getSession(sim.currentSessionIndex)
        local progress
        if sess and sess.isTimedRace then
          -- a timed race (BRSCC races are 20 minutes): the share of the duration run when the red was first shown
          local durS = (G.overMs and G.raceMinutes or tonumber(CX.get(sess, "durationMinutes", nil)) or G.raceMinutes or 0) * 60
          progress = durS > 0 and math.max(0, durS - red.timeLeftS) / durS or 0
        else
          local total = sess and (sess.laps or 0) - (G.lapOffset or 0) or 0
          progress = total > 0 and red.leaderLaps / total or 0
        end
        red.case = RF.case(red.leaderLaps, progress)
        if red.case == "C" then
          say(("Case C: results declared at the end of lap %d (REGS 2.6.4)"):format(math.max(0, red.leaderLaps - 1)), true)
          G.redDeclared = true
          -- The main loop applies countback before committing results.
          return
        end
        -- Case A (REGS 2.6.2): no contest, restart from the original grid. AC's own session restart does
        -- exactly that; re-gridding by hand leaves cars that haven't done a lap frozen (seen in-game).
        if red.case == "A" and ac.tryToRestartSession then
          say("Case A: no contest - the race restarts from the original grid (REGS 2.6.2)", true)
          G.red = nil
          E.setCarry({ voided = G.voided, release = true })
          G.redT, G.redRequest = -math.huge, nil       -- the stopped cars are still there until AC restarts: no second red
          for i in pairs(red.held) do physics.setGentleStop(i, false) end   -- AC's restart keeps a gentle stop: the
          if ac.tryToRestartSession() then return end                       -- whole field sat frozen on the grid (in-game)
          E.setCarry(nil)
          G.red = red
        end
        if red.case == "B" and CX.guard("caseB", function() if caseBRelaunch(red) then G.red = nil; G.caseBRelaunched = true end end)
            and G.caseBRelaunched then return end
        if red.case == "B" and G.slots then           -- no relaunch available: re-grid in place (deadlocks in-game)
          local order = RF.order(G.cross or {}, red.leaderLaps, red.running)
          for k, id in ipairs(order) do
            local slot = G.slots[k]
            if slot then physics.setCarPosition(id, slot.pos, vec3(-slot.look.x, -slot.look.y, -slot.look.z)) end   -- AC takes the tail direction
          end
        end
        say(("Case %s: restart from %s (REGS 2.6.%s)"):format(red.case,
          red.case == "A" and "the original grid" or "the order one lap before the red", red.case == "A" and "2" or "3"), true)
        G.start, G.startDone, G.held = SP.new(), false, {}
        G.start.phase = "five"                             -- grid formed: 5 s board, red lights, lights out
        for i in pairs(red.held) do G.held[i] = { placed = true, t = 0 } end   -- already on the grid
        G.red = nil
      end)
    end

end

function M.session(E, dt, snap, L, running)
  local G, say, name, isSC, writeReport, caseBRelaunch, meetingDir = E.G, E.say, E.name, E.isSC, E.writeReport, E.caseBRelaunch, E.meetingDir
    -- 1h. red flag in practice / qualifying (REGS 2.6.1, 2.3.1; sessionred.lua): every car back to the pit
    -- lane; the AI are held in their boxes (AC's forced-braking counter, as the Safety Car is held: seen to work)
    if G.kind ~= "race" and running then
      CX.guard("sessionRed", function()
        G.sred = G.sred or SR.new()
        local st = G.sred
        local stopped, any = false, false
        for _, h in ipairs(G.hazards or {}) do any = true; if h.severity == 2 then stopped = true end end
        G.sredStopT = stopped and (G.sredStopT or 0) + dt or 0
        local allIn = true
        for i, sn in pairs(snap) do
          if not sn.inPit and not sn.retired and not (G.out and G.out[i]) and not D.isHazard(G.det, i) then allIn = false end
        end
        local ev = SR.update(st, dt, { stoppedS = G.sredStopT, hazards = any, clerkRed = G.redRequest ~= nil,
          timeLeftS = (sim.sessionTimeLeft or 0) / 1000, allIn = allIn })
        G.redRequest = nil
        if ev == "red" then
          local onTrack = {}
          for i, sn in pairs(snap) do if not sn.inPit then onTrack[#onTrack + 1] = i end end
          SR.markLaps(st, onTrack)
          st.held = {}
          say("RED FLAG - session stopped. Slow down, no overtaking, return to the pit lane (REGS 2.6.1)", true)
        elseif ev == "resume" or ev == "ended" then
          for i in pairs(st.held or {}) do physics.setAIStopCounter(i, 0); physics.awakeCar(i) end
          for i in pairs(st.req or {}) do physics.setAIPitStopRequest(i, false) end
          st.held, st.req = {}, {}
          say(ev == "resume" and "GREEN - the session resumes; the pit exit is open"
            or "The session will not be resumed (REGS 2.3.1)", true)
        end
        if st.phase == "red" then
          st.holdT = (st.holdT or 0) + dt
          local renew = st.holdT >= R.redFlag.sessionHoldS / 2
          if renew then st.holdT = 0 end
          for i, sn in pairs(snap) do
            local car = ac.getCar(i)
            if car and car.isAIControlled and not (G.out and G.out[i]) then
              if car.isInPit then
                if not st.held[i] or renew then physics.setAIStopCounter(i, R.redFlag.sessionHoldS) end
                st.held[i] = true
              elseif not sn.inPit and not (st.req and st.req[i]) then
                physics.setAIPitStopRequest(i, true)
                st.req = st.req or {}; st.req[i] = true
              end
            end
          end
        end
      end)
    end

end

return M
