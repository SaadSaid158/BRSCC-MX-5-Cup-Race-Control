-- Offline unit tests for the pure-logic modules. Run from the project root:
--   luajit tests/run.lua
package.path = "src/brscc_race_control/?.lua;" .. package.path

local points = require("points")
local stewards = require("stewards")
local redflag = require("redflag")

local pass, fail = 0, 0
local function eq(name, got, want)
  if got == want then pass = pass + 1
  else fail = fail + 1; print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want))) end
end

-- points ----------------------------------------------------------------------
eq("P1", points.forPosition(1), 100)
eq("P6", points.forPosition(6), 90)
eq("P51 floor", points.forPosition(51), 0)
do
  local res = {
    { id = "a", classified = true }, { id = "b", classified = true, dsq = true },
    { id = "c", classified = true }, { id = "d", classified = false },
  }
  local p = points.race(res, { id = "c", valid = true })
  eq("race P1", p.a, 100); eq("race DSQ", p.b, 0); eq("race P2 after DSQ + FL", p.c, 99); eq("race NC", p.d, 0)
  local p2 = points.race(res, { id = "a", valid = false })
  eq("FL invalid (track limits)", p2.a, 100)
end
do
  local rounds = {}
  for i = 1, 20 do rounds[i] = { points = 50 + i, finalEvent = i >= 18 } end
  rounds[2].dsq = true; rounds[2].points = 0
  -- drops: lowest droppable = rounds 1 (51), 3 (53), 4 (54). Round 2 (DSQ) can't be dropped.
  local total = 0
  for i = 1, 20 do total = total + rounds[i].points end
  local want = total - 51 - 53 - 54 - 3 * 3   -- 3 penalty points -> -9
  local got, dropped = points.season(rounds, true, 3)
  eq("season total", got, want); eq("DSQ not dropped", dropped[2], nil)
  -- negative allowed (REGS 4.2.4)
  local neg = points.season({ { points = 0 }, { points = 0 }, { points = 0 }, { points = 5 } }, true, 4)
  eq("negative total", neg, -7)   -- keeps the 5 (3 zeros dropped), 5 - 12
  -- missed final event: final rounds can't be dropped
  local r2 = { { points = 90 }, { points = 90 }, { points = 90 }, { points = 90 },
               { points = 0, finalEvent = true }, { points = 0, finalEvent = true } }
  eq("missed final", (points.season(r2, false, 0)), 90)
end

-- stewards: track limits (NCR Ch.12 App.7 Art.1.11) ---------------------------------
do
  local d = stewards.newDriver("x")
  local acts = {}
  -- one breach per lap: each step's signal is shown at the line before the next breach
  for i = 1, 6 do acts[i] = stewards.trackLimits(d, { session = "race", lap = i, lapsTotal = 20 }).action end
  eq("TL1", acts[1], "none"); eq("TL2", acts[2], "warning"); eq("TL3", acts[3], "time")
  eq("TL4", acts[4], "time"); eq("TL5", acts[5], "drive_through"); eq("TL6", acts[6], "black")
  eq("TL time total", d.timePenaltyS, 15)
  eq("TL DSQ", d.dsq, true)
  eq("TL pen points 3+3+0+4", d.penaltyPoints, 10)
end
do  -- red flag Case B: breaches on the rolled-back laps don't count (NCR App.6 9.1f)
  local d = stewards.newDriver("rb")
  for i = 1, 5 do stewards.trackLimits(d, { session = "race", lap = i, lapsTotal = 20 }) end   -- #5 = drive-through on lap 5
  local n = stewards.rollBackTrackLimits(d, 4)                                                 -- part 1 counted 4 laps
  eq("9.1f: breaches on laps 4-5 removed", n, 2)
  eq("9.1f: ladder back to #3", d.trackLimits, 3)
  eq("9.1f: the +5 s from #4 taken back", d.timePenaltyS, 5)
  eq("9.1f: the drive-through from #5 cancelled", #d.pending, 0)
end
do
  local d = stewards.newDriver("q")
  local r = stewards.trackLimits(d, { session = "qualifying", lap = 4 })
  eq("quali delete", r.action, "delete_lap"); eq("quali lap flagged", d.deletedLaps[4], true)
  eq("quali no count", d.trackLimits, 0)
end

do -- App.7 1.11: no escalation until the car has crossed the line after the last signal
  local d = stewards.newDriver("burri")
  local ctx = { session = "race", lap = 1, lapsTotal = 20 }
  eq("hold 1 none", stewards.trackLimits(d, ctx).action, "none")
  eq("hold 2 warning", stewards.trackLimits(d, ctx).action, "warning")
  eq("hold 3 same lap held", stewards.trackLimits(d, ctx).action, "held")
  eq("hold count unchanged", d.trackLimits, 2)
  eq("hold next lap escalates", stewards.trackLimits(d, { session = "race", lap = 2, lapsTotal = 20 }).action, "time")
end

-- stewards: drive-through serving and late conversion ------------------------------
do
  local d = stewards.newDriver("dt")
  stewards.penalise(d, "drive_through", { session = "race", lap = 5, lapsTotal = 20 })
  eq("DT pending", #d.pending, 1)
  eq("DT 0 pts", d.penaltyPoints, 0)
  eq("DT lap 8 ok", stewards.onLap(d, { session = "race", lap = 8, lapsTotal = 20 }), nil)
  local dec = stewards.onLap(d, { session = "race", lap = 9, lapsTotal = 20 })
  eq("DT unserved -> DSQ", dec and dec.kind, "dsq_session"); eq("DSQ 4 pts", d.penaltyPoints, 4)
end
do
  local d = stewards.newDriver("late")
  local dec = stewards.penalise(d, "drive_through", { session = "race", lap = 17, lapsTotal = 20 })
  eq("late DT -> time", dec.kind, "time"); eq("late DT 30 s", d.timePenaltyS, 30)
  eq("late DT 0 pts", d.penaltyPoints, 0)
end
do
  local d = stewards.newDriver("served")
  stewards.penalise(d, "drive_through", { session = "race", lap = 5, lapsTotal = 20 })
  eq("served", stewards.served(d, "drive_through") ~= nil, true)
  eq("nothing pending", stewards.onLap(d, { session = "race", lap = 12, lapsTotal = 20 }), nil)
end
do
  local d = stewards.newDriver("js")
  stewards.jumpStart(d, { session = "race", lap = 0, lapsTotal = 20 })
  eq("jump start 10 s", d.timePenaltyS, 10); eq("jump start 0 pts", d.penaltyPoints, 0)
end
do -- v2 sanctions go through the stewards like any penalty (contact.lua picks them)
  local CT = require("contact")
  local ctx = { session = "race", lap = 4, lapsTotal = 20 }
  local d = stewards.newDriver("c")
  local sn = CT.sanction("race", 2)
  stewards.penalise(d, sn.kind, ctx, { seconds = sn.seconds, reason = "collision" })
  eq("contact sanction: +5 s added", d.timePenaltyS, 5)
  eq("contact sanction: 3 penalty points (NCR Ch.2 App.12 1.5)", d.penaltyPoints, 3)
  local q = stewards.newDriver("q")
  sn = CT.sanction("qualifying", 3)
  stewards.penalise(q, sn.kind, { session = "qualifying", lap = 2 }, { places = sn.places })
  eq("contact sanction: qualifying -> 5-place grid drop (REGS 4.2.2)", q.gridDrop, 5)
end

-- red flag ----------------------------------------------------------------------
eq("case A", redflag.case(1, 0.1), "A")
eq("case B (exactly 2 laps)", redflag.case(2, 0.15), "B")
eq("case C", redflag.case(15, 0.75), "C")
do
  local crossings = {
    a = { [1] = 60, [2] = 120, [3] = 180, [4] = 240 },
    b = { [1] = 61, [2] = 122, [3] = 185 },          -- passed a on lap 4? no: only 3 laps
    c = { [1] = 62, [2] = 121, [3] = 181, [4] = 239 }, -- leads at lap 4 but order counted at lap 3
    d = { [1] = 70, [2] = 140 },
    e = { [1] = 59, [2] = 119, [3] = 179 },          -- stopped, not running
  }
  local running = { a = true, b = true, c = true, d = true }
  local order, L = redflag.order(crossings, 4, running)
  eq("roll-back lap", L, 3)
  eq("order 1", order[1], "a"); eq("order 2", order[2], "c"); eq("order 3", order[3], "b")
  eq("order 4 (lapped)", order[4], "d"); eq("not running excluded", order[5], nil)
  local grid, pit = redflag.restartGrid(order, { c = { repaired = true } })
  eq("grid 2 after repair", grid[2], "b"); eq("pit lane", pit[1], "c")
  local slots = redflag.caseAGrid({ "a", "b", "c" }, { a = true, c = true })
  eq("case A gap kept", slots[2], nil); eq("case A slot 3", slots[3], "c")
  local plan = redflag.caseBPlan({ [0] = "me", [1] = "x", [2] = "y", [3] = "z" }, { 2, 0, 3, 1 }, { [3] = true }, 15, 6)
  eq("case B: restart grid in part-1 order", table.concat(plan.grid, ","), "y,me,x")
  eq("case B: a marshal-recovered car isn't restarted (REGS 2.4.2)", plan.grid[3], "x")
  eq("case B: part 1 counts one lap less than the leader (REGS 2.6.3)", plan.counted, 5)
  eq("case B: the restart runs the rest of the distance (OURS)", plan.laps, 10)
end


-- sectors / flags -------------------------------------------------------------------
local S = require("sectors")
local F = require("flags")
do
  local map = S.even(10)
  eq("sector at 0", S.at(map, 0), 1); eq("sector at 0.95", S.at(map, 0.95), 10); eq("sector wrap", S.at(map, 1.02), 1)
  eq("prev of 1", S.prev(map, 1), 10); eq("next of 10", S.next(map, 10), 1)
  local bad = S.normalise({ { from = 2 } }); eq("bad map -> even", #bad, 12)
  local st = F.new(map)
  F.update(st, { { spline = 0.55, severity = 2 } }, 0.016)
  eq("double at sector 6", st.level[6], 2); eq("single at post before", st.level[5], 1)
  eq("green after", st.green[7], 1); eq("sector 4 clear", st.level[4], 0)
  -- look-ahead: 2 km lap, car 100 m before sector 5 (starts at 0.4) sees its yellow
  eq("look-ahead", (F.levelFor(st, 0.4 - 100 / 2000, 2000)), 1)
  eq("too far for look-ahead", (F.levelFor(st, 0.3, 2000)), 0)
  F.update(st, {}, 1); eq("hold keeps yellow", st.level[6], 2)
  F.update(st, {}, 5); eq("clears after hold", st.level[6], 0); eq("all clear", F.any(st), false)
end

-- detect -------------------------------------------------------------------------
local D = require("detect")
do
  local st = D.new()
  local function tick(s, t) local h; for _ = 1, math.floor(t / 0.1) do h = D.hazards(st, { [3] = s }, 0.1) end; return h end
  tick({ spline = 0.2, speed = 0, wheelsOut = 0 }, 3)
  eq("not armed on grid", D.isHazard(st, 3), false)
  tick({ spline = 0.2, speed = 120, wheelsOut = 0 }, 1)
  local h = tick({ spline = 0.3, speed = 5, wheelsOut = 0 }, 2)
  eq("stopped on track = double", h[1] and h[1].severity, 2)
  tick({ spline = 0.3, speed = 80, wheelsOut = 0 }, 1)
  eq("still hazard (clearForS)", D.isHazard(st, 3), true)
  tick({ spline = 0.32, speed = 80, wheelsOut = 0 }, 2)
  eq("cleared", D.isHazard(st, 3), false)
  h = tick({ spline = 0.4, speed = 30, wheelsOut = 4 }, 0.2)
  eq("slow off track = single", h[1] and h[1].severity, 1)
  -- past the chequered flag: AC's AI parks on the cool-down lap (seen in-game 2026-12-12, yellows at Abbey)
  local st3 = D.new()
  local function tick3(sn, t) local hh; for _ = 1, math.floor(t / 0.1) do hh = D.hazards(st3, { [5] = sn }, 0.1) end; return hh end
  tick3({ spline = 0.2, speed = 120, wheelsOut = 0 }, 1)
  tick3({ spline = 0.25, speed = 0, wheelsOut = 0, finished = true }, 5)
  eq("finished car stopped on track: no incident", D.isHazard(st3, 5), false)
  tick3({ spline = 0.3, speed = 120, wheelsOut = 0 }, 1)
  tick3({ spline = 0.31, speed = 0, wheelsOut = 0 }, 3)
  eq("...the same car stopped before finishing is one", D.isHazard(st3, 5), true)
  tick3({ spline = 0.31, speed = 0, wheelsOut = 0, finished = true }, 0.2)
  eq("...and its hazard clears once it's classified as finished", D.isHazard(st3, 5), false)
  -- track limits: one breach per excursion
  local st2 = D.new()
  local s = { speed = 150, wheelsOut = 1 }
  eq("TL too brief", D.trackLimit(st2, 1, s, 0.1), false)
  eq("TL breach after 0.3 s", D.trackLimit(st2, 1, s, 0.25), true)
  eq("TL same excursion", D.trackLimit(st2, 1, s, 0.016), false)
  s.wheelsOut = 0; D.trackLimit(st2, 1, s, 0.5); eq("not rearmed yet", D.trackLimit(st2, 1, { speed = 150, wheelsOut = 1 }, 0.4), false)
  s.wheelsOut = 0; D.trackLimit(st2, 1, s, 1.1)
  eq("one incident: back off within 5 s of the breach (a spin crossing the line twice) is not a second breach",
    D.trackLimit(st2, 1, { speed = 150, wheelsOut = 1 }, 0.4), false)
  s.wheelsOut = 0; D.trackLimit(st2, 1, s, 5.0); eq("rearmed after the incident", D.trackLimit(st2, 1, { speed = 150, wheelsOut = 1 }, 0.4), true)
  -- NCR App.7 1.6 "justifiable reason" (OURS: contact within 2 s, or a hazard within 150 m ahead)
  eq("justified: hit by another car 1 s before", D.justified(100, 99, nil), "pushed off by contact")
  eq("justified: a stopped car 80 m ahead", D.justified(100, nil, 80), "avoiding an incident ahead")
  eq("not justified: contact 5 s ago", D.justified(100, 95, nil), nil)
  eq("not justified: a spin of your own (no contact, nothing ahead)", D.justified(100, nil, nil), nil)
  eq("not justified: a hazard far up the road", D.justified(100, nil, 600), nil)
  eq("kerb ignored (beyond=0)", D.trackLimit(D.new(), 1, { speed = 150, wheelsOut = 2, beyond = 0 }, 1), false)
  eq("pit lane ignored", D.trackLimit(D.new(), 1, { speed = 150, wheelsOut = 4, inPit = true }, 0.016), false)
end

-- yellow passes -----------------------------------------------------------------------
local YP = require("yellowpass")
do
  local L = 2000
  local st = YP.new()
  local function step(sa, sb, lvl, now, lapA)
    return YP.update(st, {
      [1] = { spline = sa, lap = lapA or 0, level = lvl }, [2] = { spline = sb, lap = 0, level = lvl } }, L, now)
  end
  step(0.500, 0.505, 1, 0)                  -- car 1 is 10 m behind car 2, under yellow
  local ev = step(0.506, 0.505, 1, 0.1)     -- car 1 passes
  eq("pass under yellow", ev[1] and ev[1].type, "pass"); eq("passer", ev[1] and ev[1].passer, 1)
  ev = step(0.506, 0.507, 1, 0.2)           -- car 2 back ahead (it re-passed)
  eq("given back", ev[1] and ev[1].type, "given_back"); eq("no new offence", ev[2], nil)
  -- green pass is fine
  local st2 = YP.new(); st = st2
  step(0.600, 0.605, 0, 0); ev = step(0.606, 0.605, 0, 0.1); eq("green pass ok", #ev, 0)
  -- passing the stricken car is allowed
  st = YP.new()
  YP.update(st, { [1] = { spline = 0.5, lap = 0, level = 2 }, [2] = { spline = 0.505, lap = 0, level = 2, hazard = true } }, L, 0)
  ev = YP.update(st, { [1] = { spline = 0.506, lap = 0, level = 2 }, [2] = { spline = 0.505, lap = 0, level = 2, hazard = true } }, L, 0.1)
  eq("hazard car pass ok", #ev, 0)
  -- not given back -> expired after a lap and 20 s
  st = YP.new()
  step(0.500, 0.505, 1, 0); step(0.506, 0.505, 1, 0.1)
  ev = step(0.9, 0.5, 0, 30, 1)
  eq("expired", ev[1] and ev[1].type, "expired")
  -- lapping under yellow is still an overtake (positions across the lap boundary)
  st = YP.new()
  step(0.999, 0.002, 1, 0, 5); ev = step(0.004, 0.003, 1, 0.1, 6)
  eq("pass across line", ev[1] and ev[1].type, "pass")
end


-- autoposts ------------------------------------------------------------------------------
local AP = require("autoposts")
do
  -- track builder: list of { len=, turnDeg= } segments driven in order; returns pos(t), length
  local function track(segs)
    local pts, x, z, h, L = {}, 0, 0, 0, 0
    for _, sgm in ipairs(segs) do L = L + sgm.len end
    local n = 4000
    local per = L / n
    local si, rem = 1, segs[1].len
    for i = 0, n do
      pts[i] = { x, z }
      local sgm = segs[si]
      h = h + math.rad(sgm.turn or 0) * per / sgm.len
      x, z = x + math.cos(h) * per, z + math.sin(h) * per
      rem = rem - per
      if rem <= 1e-9 and si < #segs then si = si + 1; rem = rem + segs[si].len end
    end
    return function(t) local p = pts[math.floor((t % 1) * n)]; return p[1], p[2] end, L
  end
  -- stadium: 700 m straight, 180 deg hairpin (r=100), 700 m straight, 180 deg hairpin
  local pos, L = track({ { len = 700 }, { len = math.pi * 100, turn = 180 }, { len = 700 }, { len = math.pi * 100, turn = 180 } })
  local cs = AP.corners(pos, L)
  eq("stadium: 2 corners", #cs, 2)
  local map = AP.build(pos, L)
  local maxGap, minGap = 0, 1e9
  for k = 1, #map do
    local a, b = map[k].from, map[k % #map + 1].from
    local g = ((b - a) % 1) * L
    maxGap, minGap = math.max(maxGap, g), math.min(minGap, g)
  end
  eq("stadium: no gap > 350 m", maxGap <= 350.5, true)
  eq("stadium: no posts < 120 m apart", minGap >= 119.5, true)
  eq("stadium: first post at start/finish", map[1].from, 0)
  -- a post sits shortly before each hairpin entry (700 m and 700+314+700 m)
  local function postNear(m) for _, p in ipairs(map) do local d = ((m / L - p.from) % 1) * L; if d >= 10 and d <= 80 then return true end end return false end
  eq("stadium: post before hairpin 1", postNear(700), true)
  eq("stadium: post before hairpin 2", postNear(700 + math.pi * 100 + 700), true)
  -- rounded rectangle with 4 x 90 deg corners and a long back straight
  local pos2, L2 = track({ { len = 900 }, { len = 80, turn = 90 }, { len = 300 }, { len = 80, turn = 90 },
    { len = 900 }, { len = 80, turn = 90 }, { len = 300 }, { len = 80, turn = 90 } })
  eq("rectangle: 4 corners", #AP.corners(pos2, L2), 4)
  -- names from sections.ini
  local secs = AP.sectionsFromIni({ sections = { SECTION_0 = { IN = { "0.33" }, OUT = { "0.36" }, TEXT = { "Copse" } },
    OTHER = { X = { "1" } } } })
  eq("sections parsed", #secs, 1); eq("section name", secs[1] and secs[1].name, "Copse")
  local named = AP.build(pos2, L2, { sections = { { from = 0.33, to = 0.37, name = "Copse" } } })
  local hasCopse = false
  for _, p in ipairs(named) do if p.name:find("Copse") then hasCopse = true end end
  eq("corner named from sections.ini", hasCopse, true)
  -- straight line (no corners) still gets posts every <= 350 m
  local pos3, L3 = track({ { len = 1000 }, { len = 1000 } })
  local m3 = AP.build(pos3, L3)
  eq("no corners: filled", #m3 >= 6, true)
end

-- gaps ---------------------------------------------------------------------------------------------
local GP = require("gaps")
do
  local st = GP.new()
  -- car 1 ahead by 0.05 lap; both at 100 s/lap -> 5 s gap
  for k = 0, 300 do
    local t = k * 0.5
    local p1, p2 = t / 100 + 0.05, t / 100
    GP.update(st, 1, math.floor(p1), p1 % 1, t)
    GP.update(st, 2, math.floor(p2), p2 % 1, t)
  end
  local g = GP.interval(st, 1, 2)
  eq("gap ~5 s", g and math.abs(g - 5) < 0.6, true)
  -- spline wraps a frame before the lap counter: no jump backwards
  local st2 = GP.new()
  GP.update(st2, 1, 0, 0.99, 100); GP.update(st2, 1, 0, 0.01, 101); GP.update(st2, 1, 1, 0.02, 102)
  eq("wrap handled", GP.progress(st2, 1) > 1 and GP.progress(st2, 1) < 1.05, true)
  -- lapped
  local st3 = GP.new()
  for k = 0, 400 do local t = k * 0.5
    GP.update(st3, 1, math.floor(t / 50), (t / 50) % 1, t); GP.update(st3, 2, math.floor(t / 100), (t / 100) % 1, t) end
  local gg, down = GP.interval(st3, 1, 2)
  eq("lapped -> laps down", (gg == nil and (down or 0) >= 1) or gg ~= nil, true)
end

-- settings ------------------------------------------------------------------------------------------
do
  local SET = require("settings")
  SET.memoryOnly = true
  SET.load()
  eq("default mode practice", SET.get("hudMode"), "practice")
  SET.set("trackLimitWheels", 4)
  eq("setting applied to rules", require("rules").trackLimitWheels, 4)
  SET.set("trackLimitWheels", 1)
end

-- race.ini ------------------------------------------------------------------------------------------
do
  local RI = require("raceini")
  -- sections out of order, like CM writes them
  local text = "[CAR_0]\r\nSKIN=blue\r\nMODEL=-\r\nDRIVER_NAME=Saad Said\r\n\r\n[CAR_2]\r\nMODEL=mx5\r\nDRIVER_NAME=Bea\r\n" ..
    "AI_LEVEL=100\r\nAI_AGGRESSION=50\r\n\r\n[RACE]\r\nCARS=4\r\nTRACK=ks_silverstone\r\n\r\n[CAR_1]\r\nMODEL=mx5\r\n" ..
    "DRIVER_NAME=Al\r\nAI_LEVEL=95\r\n\r\n[CAR_3]\r\nMODEL=mx5\r\nDRIVER_NAME=Cy\r\n\r\n[SESSION_0]\r\nTYPE=3\r\nLAPS=10\r\n"
  local ini = RI.parse(text)
  eq("ini: track read", ini.sections.RACE.TRACK, "ks_silverstone")
  local e = RI.entries(ini)
  eq("ini: entries in CAR_n order", table.concat({ e[1].name, e[2].name, e[3].name, e[4].name }, ","), "Saad Said,Al,Bea,Cy")
  eq("ini: player flagged", e[1].isPlayer, true)
  eq("ini: AI level kept", e[3].keys.AI_LEVEL, "100")

  -- grid: Cy, Saad, Bea, Al -> player in slot 2, AI in grid order on CAR_1..3
  local out, slot = RI.forSession(e, { "Cy", "Saad Said", "Bea", "Al" }, { name = "Race 1", type = 3, laps = 12, raceLaps = 12 })
  eq("ini: player slot", slot, 2)
  local back = RI.parse(out)
  eq("ini: starting position written", back.sections.SESSION_0.STARTING_POSITION, "2")
  eq("ini: AI grid order", back.sections.CAR_1.DRIVER_NAME .. "," .. back.sections.CAR_2.DRIVER_NAME .. "," ..
    back.sections.CAR_3.DRIVER_NAME, "Cy,Bea,Al")
  eq("ini: player stays CAR_0", back.sections.CAR_0.DRIVER_NAME, "Saad Said")
  eq("ini: AI keeps its own level", back.sections.CAR_2.AI_LEVEL, "100")
  eq("ini: car count", back.sections.RACE.CARS, "4")
  eq("ini: race laps", back.sections.RACE.RACE_LAPS, "12")
  eq("ini: race starts on the grid", back.sections.SESSION_0.SPAWN_SET, "START")
  -- a driver missing from the grid goes to the back
  local _, slot2 = RI.forSession(e, { "Al", "Bea", "Cy" }, { name = "Q", type = 2, minutes = 15 })
  eq("ini: unlisted player to the back", slot2, 4)
end

-- meeting ----------------------------------------------------------------------------------------------
do
  local MT = require("meeting")
  local entries = { { name = "Me", isPlayer = true, keys = {} }, { name = "A", keys = {} }, { name = "B", keys = {} },
    { name = "C", keys = {} }, { name = "D", keys = {} } }
  local m = MT.new("t1", "ks_silverstone", entries, { qualiMinutes = 15, raceLaps = 10 })
  eq("meeting starts in qualifying", MT.current(m).key, "qualifying")
  eq("qualifying spec: minutes", MT.spec(m).minutes, 15)

  -- qualifying: C fastest, Me 2 laps only (REGS 2.3.2 -> back), D no valid lap
  local order = MT.recordQualifying(m, {
    { name = "Me", bestMs = 60000, laps = 2 }, { name = "A", bestMs = 61000, laps = 5 },
    { name = "B", bestMs = 61500, laps = 4 }, { name = "C", bestMs = 60500, laps = 6 }, { name = "D", laps = 3 } })
  eq("quali order: short-run driver and no-time to the back", table.concat(order, ","), "C,A,B,D,Me")

  -- a 2-place grid drop for A carried from qualifying
  MT.carryLedger(m, { A = { gridDrop = 2, penaltyPoints = 3 } })
  local g1 = MT.advance(m)
  eq("race 1 grid with A dropped 2", table.concat(g1, ","), "C,B,D,A,Me")
  eq("race 1 spec: laps", MT.spec(m).laps, 10)
  eq("penalty points carried", m.drivers.A.penaltyPoints, 3)

  -- race 1: B wins; Me lapped (9 laps, within 4 min) classified; D 7 laps (< 80% of 10 = 8) NC;
  -- A crosses 5 minutes after the winner -> NC; C a +10 s penalty drops behind Me
  local out = MT.recordRace(m, {
    { name = "B", laps = 10, finishMs = 900000, bestMs = 88000 },
    { name = "C", laps = 10, finishMs = 902000, penaltyS = 10, bestMs = 87000 },
    { name = "A", laps = 10, finishMs = 1200001 },
    { name = "Me", laps = 9, finishMs = 960000 },
    { name = "D", laps = 7, finishMs = 950000 } })
  local names, cls = {}, {}
  for _, r in ipairs(out) do names[#names + 1] = r.name; cls[#cls + 1] = r.classified and "y" or "n" end
  eq("race 1 order", table.concat(names, ","), "B,C,A,Me,D")
  eq("race 1 classified flags (Art.1.11)", table.concat(cls, ","), "y,y,n,y,n")
  eq("winner points", out[1].points, 100)
  eq("P2 + fastest lap", out[2].points, 99)
  eq("lapped finisher scores 3rd place", out[4].points, 96)
  eq("NC scores nothing", out[5].points, 0)

  -- race 2's grid is race 1's result
  local g2 = MT.advance(m)
  eq("race 2 grid from race 1", table.concat(g2, ","), "B,C,A,Me,D")
  -- a grid drop past the back puts the driver last
  eq("drop past the back -> last", table.concat(MT.applyGridDrops({ "X", "Y", "Z" }, { X = 9 }), ","), "Y,Z,X")
  eq("drop capped at 10 places", #MT.applyGridDrops({ "X" }, { X = 50 }), 1)

  MT.recordRace(m, { { name = "Me", laps = 10, finishMs = 900000 }, { name = "B", laps = 10, finishMs = 901000 } })
  MT.advance(m)
  MT.recordRace(m, { { name = "Me", laps = 10, finishMs = 900000 } })
  MT.advance(m)
  eq("meeting finished after race 3", MT.finished(m), true)
  eq("standings leader", MT.standings(m)[1].name, "Me")
end

-- post names from sections.ini (the and/or trap named every post after the first section)
do
  local AP = require("autoposts")
  local secs = AP.sectionsFromIni({ sections = {
    SECTION_0 = { IN = { 0.953 }, OUT = { 1 }, TEXT = { "Pits Straight" } },
    SECTION_1 = { IN = { 0 }, OUT = { 0.027 }, TEXT = { "Pits Straight" } },
    SECTION_2 = { IN = { 0.065 }, OUT = { 0.128 }, TEXT = { "Abbey" } } } })
  eq("posts: mid-lap point is in no section", AP.sectionName(secs, 0.5), nil)
  eq("posts: Abbey found", AP.sectionName(secs, 0.1), "Abbey")
  eq("posts: pit straight across the line", AP.sectionName(secs, 0.99), "Pits Straight")
end

-- race numbers --------------------------------------------------------------------------------------
do
  local RN = require("racenum")
  eq("number from ui_skin.json", RN.fromSkin("07_max5_anemaracing_rood", '{ "number": "7", "priority": 4 }'), "7")
  eq("placeholder 0 -> folder prefix", RN.fromSkin("01_max5_blue_and_white", '{ "number": "0" }'), "01")
  eq("junk number -> folder digits", RN.fromSkin("RotterGraafRacing_76_Wilco", '{ "number": "DynamixxRED_Lenaerts" }'), "76")
  eq("digits at the end of the folder", RN.fromSkin("KrabbyRacing88", nil), "88")
  eq("numeric json value", RN.fromSkin("x", '{ "number": 46 }'), "46")
  eq("00 prefix is no number", RN.fromSkin("00_max5-red-red", '{ "number": "0" }'), nil)
  eq("nothing usable", RN.fromSkin("UGX_Black", '{ "number": "" }'), nil)
  local a = RN.assign({ [0] = "01", [1] = nil, [2] = "90", [3] = nil }, 4)
  eq("unnumbered car gets a free number from 90", a[1], "91")
  eq("second unnumbered car gets the next free one", a[3], "92")
  eq("painted numbers kept", a[0] .. "," .. a[2], "01,90")
  -- the cars follow the grid, the numbers follow the driver
  local roster = { { name = "Me", number = "02" }, { name = "A" }, { name = "B" }, { name = "C", number = "91" }, { name = "D" } }
  local q = RN.assign({ [0] = "02", [3] = "91" }, 5, { [0] = "Me", "A", "B", "C", "D" }, roster)
  eq("roster numbers in qualifying", table.concat(q, ",", 0, 4), "02,90,92,91,93")
  local r = RN.assign({ [0] = "02", [2] = "91" }, 5, { [0] = "Me", "D", "C", "A", "Safety Car" }, roster)   -- B is banned
  eq("roster numbers kept on another grid, with a driver missing", table.concat(r, ",", 0, 3), "02,93,91,90")
  eq("a car outside the entry list clashes with nobody", r[4], "94")
end

-- M2: standing start (REGS 2.5.2, NCR App.6) --------------------------------------------------------
do
  local SP = require("startproc")
  local st = SP.new(function() return 3 end)            -- lights out 3 s after red
  local v = SP.update(st, 0.1)
  eq("start: 1-minute board first", v.board, "1 MIN")
  for _ = 1, 600 do v = SP.update(st, 0.1) end            -- 60 s
  eq("start: then the 30 s board", v.board, "30 SEC")
  for _ = 1, 300 do v = SP.update(st, 0.1) end
  eq("start: green-flag lap after 30 s", v.greenLap, true)
  eq("start: no board on the green-flag lap", v.board, nil)
  v = SP.update(st, 0.1, { gridComplete = true })
  eq("start: 5 s board once the grid is complete", v.board, "5 SEC")
  eq("start: not a jump while still", SP.isJump(st, 0.2), false)
  eq("start: moving 1 m before lights out is a jump (App.6 Art.7)", SP.isJump(st, 1.0), true)
  for _ = 1, 52 do v = SP.update(st, 0.1) end
  eq("start: board withdrawn after 5 s", v.board, nil)
  eq("start: lights still off", v.lights, "off")
  for _ = 1, 52 do v = SP.update(st, 0.1) end
  eq("start: red lights 5 s after the board (REGS 2.5.2 V)", v.lights, "red")
  for _ = 1, 32 do v = SP.update(st, 0.1) end
  eq("start: lights out after the random delay", v.lights, "out")
  eq("start: race started", v.started, true)
  eq("start: no jump once started", SP.isJump(st, 5), false)
  eq("start: laggard to the back (REGS 2.5.4)", table.concat(SP.regrid({ "A", "B", "C", "D" }, { B = true }), ","), "A,C,D,B")
  local delays = {}
  for k = 1, 200 do
    local s2 = SP.new(); s2.phase = "withdrawn"; s2.t = 99
    SP.update(s2, 0.01); delays[#delays + 1] = s2.outAfter
  end
  local lo, hi = math.huge, -math.huge
  for _, d in ipairs(delays) do lo, hi = math.min(lo, d), math.max(hi, d) end
  eq("start: lights-out delay within 2-7 s (NCR 6.13)", lo >= 2 and hi <= 7, true)
end

-- M2: blue flags (NCR App.8 1.7 b/c) ---------------------------------------------------------------
do
  local BF = require("blueflags")
  eq("blue: none when nobody close", BF.signal(nil), nil)
  eq("blue: stationary when a faster car is close", BF.signal(1.5), "stationary")
  eq("blue: waved when it's trying to pass", BF.signal(0.5), "waved")
  eq("blue: none at 4 s", BF.signal(4), nil)
  local st = BF.new()
  eq("blue: one waved post isn't ignoring", BF.atPost(st, 3, 1, "waved"), false)
  eq("blue: same post twice counts once", BF.atPost(st, 3, 1, "waved"), false)
  BF.atPost(st, 3, 2, "waved")
  eq("blue: ignored after 3 posts -> reported", BF.atPost(st, 3, 3, "waved"), true)
  eq("blue: reported once", BF.atPost(st, 3, 4, "waved"), false)
  BF.atPost(st, 3, 5, nil)
  eq("blue: letting it by resets", st.cars[3].waved, 0)
end

-- M2: after the chequered flag (REGS 2.8) ------------------------------------------------------------
do
  local CD = require("cooldown")
  local st = CD.new()
  CD.finished(st, "A"); CD.finished(st, "B"); CD.finished(st, "C")
  eq("cooldown: holding station is fine", #CD.check(st, { A = 10.2, B = 10.1, C = 10.0 }), 0)
  local p = CD.check(st, { A = 10.3, B = 10.4, C = 10.2 })
  eq("cooldown: B passed A after the flag (REGS 2.8 II)", #p == 1 and p[1].passer == "B" and p[1].passed == "A", true)
  eq("cooldown: reported once", #CD.check(st, { A = 10.4, B = 10.5, C = 10.3 }), 0)
  eq("cooldown: passing a car in the pit lane is fine", #CD.check(st, { B = 10.6, C = 10.5 }), 0)
  -- on the road (metres on a 3000 m lap): only a full pass counts
  do
    local s2 = CD.new()
    local function at(a, b) return #CD.check(s2, { A = a and 5 + a / 3000, B = b and 5 + b / 3000 }, 3000) end
    local n = at(100, 98)
    for k = 1, 20 do n = n + at(100 + k * 10, 100 + k * 10 + (k % 2 == 0 and 1 or -1)) end
    eq("cooldown: side by side, swapping the lead by a metre, is no pass", n, 0)
    eq("cooldown: a length behind", at(320, 310), 0)
    eq("cooldown: alongside, not past yet", at(330, 331), 0)
    eq("cooldown: a length ahead: passed", at(340, 346), 1)
    at(400, 390); at(nil, 420)
    eq("cooldown: a car that stopped and came back wasn't passed", at(410, 440), 0)
  end
end

-- M3: Safety Car (NCR App.8 Art.2) ---------------------------------------------------------------------
do
  local N = require("neutral")
  local sc = N.newSC(2979)                                  -- Silverstone International, under 2 miles
  eq("sc: lights off at 50% on a short circuit (2.10)", sc.lightsOffAt, 0.5)
  eq("sc: 25% on a long one", N.newSC(5891).lightsOffAt, 0.75)
  local ev
  local dep = require("rules").sc.deployAfterS
  for _ = 1, dep * 10 - 10 do ev = N.updateSC(sc, 0.1, { started = true, stoppedOnTrack = true, hazards = true, leaderLap = 3 }) end
  eq("sc: not yet 1 s before R.sc.deployAfterS", ev, nil)
  for _ = 1, 15 do ev = N.updateSC(sc, 0.1, { started = true, stoppedOnTrack = true, hazards = true, leaderLap = 3 }) or ev end
  eq("sc: deployed after a car stopped on track R.sc.deployAfterS", ev, "deploy")
  eq("sc: active", N.scActive(sc), true)
  -- hazards cleared, but still lap 3: stays out at least a lap (2.9)
  for _ = 1, 200 do ev = N.updateSC(sc, 0.1, { started = true, hazards = false, leaderLap = 3, leaderSpline = 0.6 }) end
  eq("sc: out for at least one lap", sc.phase, "deployed")
  ev = N.updateSC(sc, 0.1, { started = true, hazards = false, leaderLap = 4, leaderSpline = 0.3 })
  eq("sc: lights stay on before the 2.10 point", ev, nil)
  ev = N.updateSC(sc, 0.1, { started = true, hazards = false, leaderLap = 4, leaderSpline = 0.55 })
  eq("sc: lights off at the 2.10 point", ev, "lights_off")
  ev = N.updateSC(sc, 0.1, { started = true, hazards = false, leaderLap = 5, leaderCrossed = true })
  eq("sc: green when the leader reaches the line (2.12)", ev, "green")
  eq("sc: race not void after green racing", N.raceVoid(sc), false)
  eq("sc: a race never run under green is void (App.9 1.13)", N.raceVoid(N.newSC(2979)), true)
end

-- M3: Code 60 (NCR App.8 Art.3) ---------------------------------------------------------------------------
do
  local N = require("neutral")
  local c = N.newC60()
  eq("c60: called", N.callC60(c, 5), true)
  eq("c60: countdown board", N.c60Board(c, 5), "countdown")
  local ev
  for _ = 1, 160 do ev = N.updateC60(c, 0.1, { hazards = true }) or ev end
  eq("c60: active after the 15 s countdown (3.2)", ev, "active")
  eq("c60: board waved on the first lap (3.3)", N.c60Board(c, 5), "waved")
  eq("c60: then held stationary", N.c60Board(c, 6), "stationary")
  eq("c60: 150 km/h right after the board is still slowing down", N.c60Speeding(c, 1, 150, 3), false)
  c.t = 10
  eq("c60: 64 km/h is within tolerance", N.c60Speeding(c, 1, 64, 5), false)
  N.c60Speeding(c, 1, 80, 1)
  eq("c60: 80 km/h for 2 s is speeding (3.5)", N.c60Speeding(c, 1, 80, 1.1), true)
  eq("c60: reported once", N.c60Speeding(c, 1, 80, 1), false)
  local slowing = false
  for k = 0, 9 do slowing = N.c60Speeding(c, 2, 150 - k * 5, 1) or slowing end
  eq("c60: a car coasting down from 150 (5 km/h a second) is complying, not speeding", slowing, false)
  for _ = 1, 110 do ev = N.updateC60(c, 0.1, { hazards = false }) or ev end
  eq("c60: prepare to go green once clear (3.7)", ev, "prepare_green")
  for _ = 1, 310 do ev = N.updateC60(c, 0.1, { hazards = false }) or ev end
  eq("c60: green everywhere (3.8)", ev, "green")
  eq("c60: no speeding once green", N.c60Speeding(c, 1, 150, 5), false)
end

-- practice / qualifying red flag (REGS 2.6.1, 2.3.1)
do
  local SR = require("sessionred")
  local F = require("rules").redFlag
  local st = SR.new()
  eq("sred: a short stop is no red", SR.update(st, 0.1, { stoppedS = F.sessionAutoAfterS - 1, hazards = true, timeLeftS = 900 }), nil)
  eq("sred: a car stopped on track long enough -> red", SR.update(st, 0.1, { stoppedS = F.sessionAutoAfterS, hazards = true, timeLeftS = 900 }), "red")
  SR.markLaps(st, { 1, 2 })
  eq("sred: no lap counts while red", SR.lapCounts(st, 1), false)
  local ev
  for _ = 1, math.ceil(F.sessionMinRedS / 0.1) do ev = SR.update(st, 0.1, { hazards = true, timeLeftS = 900 }) or ev end
  eq("sred: hazards still there -> still red", ev, nil)
  for _ = 1, math.ceil(F.sessionClearS / 0.1) + 1 do ev = SR.update(st, 0.1, { hazards = false, timeLeftS = 900 }) or ev end
  eq("sred: circuit clear but cars still out on track -> still red (REGS 2.6.1)", ev, nil)
  ev = SR.update(st, 0.1, { hazards = false, timeLeftS = 900, allIn = true })
  eq("sred: circuit clear and everyone in the pit lane -> resume", ev, "resume")
  eq("sred: the lap the red fell in doesn't count", SR.lapCounts(st, 2), false)
  eq("sred: the next one does", SR.lapCounts(st, 2), true)
  st = SR.new()
  SR.update(st, 0.1, { clerkRed = true, timeLeftS = 900 })
  for _ = 1, math.ceil((F.sessionMinRedS + F.sessionClearS) / 0.1) + 2 do ev = SR.update(st, 0.1, { hazards = false, timeLeftS = 60, allIn = true }) or ev end
  eq("sred: too little time left -> not resumed (REGS 2.3.1)", ev, "ended")
end

-- Safety Car queue controller (ai.lua M.queueCap): feed-forward on the SC's speed, aim well inside 5 lengths
do
  _G.physics = _G.physics or {}
  local AI = require("ai")
  local Q = require("rules").sc.queue
  local cap = AI.queueCap(400, 100, 100)
  eq("queue: far back -> catch-up pace", cap, require("rules").sc.catchUpKmh)
  -- eases off in time: lifting off from there brings it down to the queue's pace by the target gap
  local c200, c80 = AI.queueCap(200, 70, 70), AI.queueCap(80, 70, 70)
  eq("queue: catching up, already easing off 200 m back", c200 < 115 and c200 > 100, true)
  eq("queue: ...and close to the queue's pace 80 m back", c80 < 90 and c80 > 70, true)
  cap = AI.queueCap(Q.targetM, 100, 100)
  eq("queue: at the target gap -> the SC's speed", cap, 100)
  local capFar = AI.queueCap(40, 100, 100)
  eq("queue: 40 m back closes faster than the SC, but not flat out", capFar > 100 and capFar <= 100 + Q.aboveKmh, true)
  local capNear, thr = AI.queueCap(6, 100, 100)
  eq("queue: too close -> slower than the SC", capNear < 100, true)
  eq("queue: a few metres back -> throttle still on", thr, 1)
  local _, thr2 = AI.queueCap(Q.tooCloseM - 1, 100, 100)
  eq("queue: right on its tail -> off the throttle", thr2, 0)
  cap = AI.queueCap(Q.targetM, 70, 100)
  eq("queue: never faster than the car ahead's own speed reference", cap, 70)
end

-- pit exit under the Safety Car (NCR App.8 2.8)
do
  local N = require("neutral")
  local L = 2000
  eq("pit exit: queue 500 m away -> clear", N.pitExitClear({ 0.5 - 500 / L }, 0.5, L), true)
  eq("pit exit: queue 100 m before it -> closed", N.pitExitClear({ 0.5 - 100 / L }, 0.5, L), false)
  eq("pit exit: queue just past it -> closed", N.pitExitClear({ 0.5 + 10 / L }, 0.5, L), false)
  eq("pit exit: queue well past it -> clear", N.pitExitClear({ 0.5 + 100 / L }, 0.5, L), true)
  eq("pit exit: unknown exit -> never held", N.pitExitClear({ 0.5 }, nil, L), true)
  local AI = require("ai")
  eq("going round: reduced speed, not catch-up (2.7)", AI.queueCap(500, 100, 100, 110), 110)
end

-- the Safety Car's engine sound (carsound.lua): which loops play, how loud and at what pitch
do
  local CS = require("carsound")
  local function heard(rpm, gas)
    local n, power, off = 0, 0, 0
    for k, m in ipairs(CS.mix(rpm, gas or 0)) do
      if m.volume > 1e-9 then n = n + 1; power = power + m.volume ^ 2; off = math.max(off, math.abs(m.pitch * CS.BASES[k] - rpm)) end
    end
    return n, math.sqrt(power), off
  end
  local most, worst = 0, 0
  for rpm = 700, 6500, 25 do local n, _, off = heard(rpm); most = math.max(most, n); worst = math.max(worst, off) end
  eq("engine sound: never more than two loops at once", most, 2)
  eq("engine sound: every loop heard is at the engine's speed", worst < 1e-6, true)
  eq("engine sound: there is always one", heard(700) >= 1 and heard(6500) >= 1, true)
  local _, idle = heard(800, 0); local _, cruise = heard(1950, 0.2); local _, flat = heard(5500, 1)
  eq("engine sound: louder with revs and throttle", idle < cruise and cruise < flat, true)
  local step = 0
  for rpm = 700, 6480, 20 do
    local _, a = heard(rpm, 0.3); local _, b = heard(rpm + 20, 0.3); step = math.max(step, math.abs(b - a) / a)
  end
  eq("engine sound: no jump in level from one loop to the next", step < 0.05, true)
end

-- Safety Car wave-by (NCR App.8 2.7): cars between the SC and the leader go past it, then round to the queue
do
  local N = require("neutral")
  local L = 2000
  local w = {}
  -- SC at 0.50; car 3 (not the leader) 30 m behind it; car 1 is the leader
  local cars = { [1] = { spline = 0.10 }, [3] = { spline = 0.50 - 30 / L } }
  local ctx = { L = L, dt = 0.1, sc = 0.50, deployed = true, active = true, queueLead = 3, leader = 1, cars = cars }
  local st, en, any = N.waveStep(w, ctx)
  eq("wave: a non-leader right behind the SC is waved by", st, 3)
  eq("wave: in progress", any, true)
  cars[3].spline = 0.50 + 10 / L                                  -- alongside / just past: still going by
  st, en, any = N.waveStep(w, ctx)
  eq("wave: still going by 10 m past", any, true)
  cars[3].spline = 0.50 + 45 / L                                  -- clear of the SC
  st, en, any = N.waveStep(w, ctx)
  eq("wave: clear past the SC -> back to its line", en[1], 3)
  eq("wave: nobody waving now", any, false)
  -- the leader right behind the SC is never waved: the SC has picked it up
  w = {}
  cars = { [1] = { spline = 0.50 - 20 / L } }
  st = N.waveStep(w, { L = L, dt = 0.1, sc = 0.50, deployed = true, active = true, queueLead = 1, leader = 1, cars = cars })
  eq("wave: the leader is picked up, not waved", st, nil)
  -- not on the SC's in-lap (lights off, 2.11), and not when the car is still far back
  cars = { [1] = { spline = 0.1 }, [3] = { spline = 0.50 - 20 / L }, [4] = { spline = 0.50 - 300 / L } }
  st = N.waveStep({}, { L = L, dt = 0.1, sc = 0.50, deployed = false, active = true, queueLead = 3, leader = 1, cars = cars })
  eq("wave: none on the in-lap", st, nil)
  st = N.waveStep({}, { L = L, dt = 0.1, sc = 0.50, deployed = true, active = true, queueLead = 4, leader = 1, cars = cars })
  eq("wave: none while the car is still catching up", st, nil)
  -- an incident just ahead of the SC: nobody is sent past into it; once it is behind, they go
  local function near(at)
    return (N.waveStep({}, { L = L, dt = 0.1, sc = 0.50, deployed = true, active = true, queueLead = 3, leader = 1,
      cars = cars, hazards = { { spline = at } } }))
  end
  eq("wave: none with the incident 200 m ahead", near(0.60), nil)
  eq("wave: goes on with the incident behind", near(0.45), 3)
  -- only on a straight, and once a period
  local function on(straight, done)
    return (N.waveStep({}, { L = L, dt = 0.1, sc = 0.50, deployed = true, active = true, queueLead = 3, leader = 1,
      cars = cars, straight = straight, done = done }))
  end
  eq("wave: not in a bend", on(false), nil)
  eq("wave: on a straight", on(true), 3)
  eq("wave: not a second time", on(true, { [3] = true }), nil)
  -- a stadium-shaped 2 km circuit: straights of 600 m and two 400 m half circles
  local function pos(t)
    local m = (t % 1) * 2000
    local r = 400 / math.pi
    if m < 600 then return m, 0 elseif m < 1000 then local a = (m - 600) / r; return 600 + r * math.sin(a), r - r * math.cos(a)
    elseif m < 1600 then return 600 - (m - 1000), 2 * r end
    local a = (m - 1600) / r; return -r * math.sin(a), r + r * math.cos(a)
  end
  eq("straight: at the start of one", N.isStraight(pos, 0.01, 250, 2000), true)
  eq("straight: not with the bend coming", N.isStraight(pos, 0.25, 250, 2000), false)
  eq("straight: not in the bend", N.isStraight(pos, 0.4, 250, 2000), false)
  eq("straight: the longest the circuit has", N.waveStraight(pos, 2000), 250)
  -- the leader crosses the line: his position resets before his lap count goes up
  local st2 = {}
  local two = { [1] = { lap = 3, spline = 0.999, ok = true }, [2] = { lap = 3, spline = 0.99, ok = true } }
  eq("leader: car 1", N.leader(st2, two, 0.1), 1)
  two[1].spline = 0.001
  eq("leader: still car 1 at the line", N.leader(st2, two, 0.1), 1)
  two[1].lap = 4
  eq("leader: still car 1 once the lap counts", N.leader(st2, two, 0.1), 1)
  two[2] = { lap = 4, spline = 0.01, ok = true }
  for _ = 1, 15 do N.leader(st2, two, 0.1) end
  eq("leader: a real change of leader counts", st2.id, 2)
  two[2].ok = false
  eq("leader: out of the race, the next one at once", N.leader(st2, two, 0.1), 1)
  -- a wave-by that never completes is given up
  w = { [3] = { t = 0 } }
  cars = { [1] = { spline = 0.1 }, [3] = { spline = 0.50 - 5 / L } }
  local en2
  for _ = 1, math.ceil(require("rules").sc.waveMaxS / 0.1) + 1 do
    _, en2 = N.waveStep(w, { L = L, dt = 0.1, sc = 0.50, deployed = true, active = true, queueLead = nil, leader = 1, cars = cars })
    if #en2 > 0 then break end
  end
  eq("wave: given up after R.sc.waveMaxS", en2[1], 3)
end

-- M3: Full Course Yellow (NCR App.8 Art.4) -----------------------------------------------------------------
do
  local N = require("neutral")
  local f = N.newFCY()
  eq("fcy: declared", N.callFCY(f), true)
  eq("fcy: can't be declared twice", N.callFCY(f), false)
  eq("fcy: 150 km/h right after it's declared is still slowing down", N.fcySpeeding(f, 2, 150, 3), false)
  f.t = 10
  eq("fcy: 84 km/h is within tolerance of 80", N.fcySpeeding(f, 2, 84, 5), false)
  N.fcySpeeding(f, 2, 100, 1)
  eq("fcy: 100 km/h for 2 s is speeding (4.5)", N.fcySpeeding(f, 2, 100, 1.1), true)
  local ev
  for _ = 1, 110 do ev = N.updateFCY(f, 0.1, { hazards = false }) or ev end
  eq("fcy: prepare to go green once clear (4.9)", ev, "prepare_green")
  for _ = 1, 310 do ev = N.updateFCY(f, 0.1, { hazards = false }) or ev end
  eq("fcy: green (4.11)", ev, "green")
  -- escalation: the stopped car is still there after 60 s -> Safety Car (4.12)
  local g = N.newFCY(); N.callFCY(g)
  ev = nil
  for _ = 1, 590 do ev = N.updateFCY(g, 0.1, { hazards = true, stoppedOnTrack = true }) or ev end
  eq("fcy: not escalated at 59 s", ev, nil)
  for _ = 1, 20 do ev = N.updateFCY(g, 0.1, { hazards = true, stoppedOnTrack = true }) or ev end
  eq("fcy: escalated to the Safety Car", ev, "escalate_sc")
  local sc = N.newSC(2979)
  eq("fcy: SC deployed straight away on escalation", N.deploySC(sc, 4) and sc.phase, "deployed")
end

-- season ties and trophies (REGS 1.4.1, 1.6.3, 1.7.3; NCR Ch.4 App.3 Art.4) ----------------------------------
do
  local SN = require("season")
  eq("tie: more wins first", SN.tieBreak({ places = { [1] = 2 } }, { places = { [1] = 1, [2] = 5 } }), -1)
  eq("tie: then more seconds", SN.tieBreak({ places = { [1] = 1, [2] = 1 } }, { places = { [1] = 1, [2] = 3 } }), 1)
  eq("tie: then all rounds", SN.tieBreak({ places = {}, allPlaces = { [3] = 1 } }, { places = {}, allPlaces = {} }), -1)
  eq("tie: still level", SN.tieBreak({}, {}), 0)
  local ents = SN.tagEntries({ { name = "Me", isPlayer = true }, { name = "Driver A" }, { name = "Driver B" } }, false, true)
  eq("trophies: the player's own choice", ents[1].rookie == true and ents[1].masters == false, true)
  local again = SN.tagEntries({ { name = "Driver A" } })
  eq("trophies: an AI driver's tag is steady", again[1].masters == ents[2].masters and again[1].rookie == ents[2].rookie, true)
  eq("trophies: never both", not (ents[2].masters and ents[2].rookie), true)
end

-- race.ini relaunch written whole (a CM championship launch left its race session behind, 2026-12-10) -------
do
  local RI = require("raceini")
  local cm = table.concat({ "[RACE]", "TRACK=ks_silverstone", "CONFIG_TRACK=international", "CARS=11", "RACE_LAPS=10",
    "[WEATHER]", "NAME=3_clear", "[CAR_0]", "MODEL=-", "[CAR_10]", "MODEL=bmw_1m", "DRIVER_NAME=Old",
    "[SESSION_0]", "NAME=Qualifying", "TYPE=2", "[SESSION_1]", "NAME=Race", "TYPE=3", "LAPS=10" }, "\r\n")
  local ours = table.concat({ "[RACE]", "CARS=3", "RACE_LAPS=3", "[CAR_0]", "MODEL=-", "[CAR_1]", "DRIVER_NAME=A",
    "[CAR_2]", "DRIVER_NAME=B", "[SESSION_0]", "NAME=Race", "TYPE=3", "LAPS=3" }, "\r\n")
  local out = RI.parse(RI.replaceRun(cm, ours))
  eq("relaunch ini: CM's race session gone", out.sections.SESSION_1, nil)
  eq("relaunch ini: our session in", out.sections.SESSION_0.NAME, "Race")
  eq("relaunch ini: a car beyond ours gone", out.sections.CAR_10, nil)
  eq("relaunch ini: [RACE] keeps the track", out.sections.RACE.TRACK .. "/" .. out.sections.RACE.CONFIG_TRACK, "ks_silverstone/international")
  eq("relaunch ini: [RACE] takes our car count", out.sections.RACE.CARS, "3")
  eq("relaunch ini: other sections kept", out.sections.WEATHER.NAME, "3_clear")
  eq("relaunch ini: no stale keys in a replaced session", out.sections.SESSION_0.DURATION_MINUTES, nil)
end

-- conditions per round and time of day per session (OURS) ---------------------------------------------------
do
  local RR = require("rules")
  eq("sun angle: 13:00 is 0", RR.sunAngle(13), 0)
  eq("sun angle: 10:00 is -48 (CM's own default)", RR.sunAngle(10), -48)
  eq("conditions: one per calendar round", #RR.conditions, #RR.calendar)
  eq("time of day: qualifying before the races", RR.sessionTimes.qualifying < RR.sessionTimes.race1, true)
end

-- the meeting's Final Instructions (briefing.lua) ---------------------------------------------------------------
do
  local MT, BR = require("meeting"), require("briefing")
  local ents = { { name = "Me", isPlayer = true, keys = {} }, { name = "A", keys = {} } }
  local m = MT.new("b", "croft", ents, { qualiMinutes = 20, raceMinutes = 20, races = 3 })
  m.seasonEvent = 4
  local b = BR.build(m, { pitboxes = 26 })
  eq("briefing: the championship round in the title", b.title, "Round 4: Croft")
  local tt = table.concat(b.sections[1].lines, " | ")
  eq("briefing: 20-minute qualifying", tt:find("Qualifying: 20 minutes", 1, true) ~= nil, true)
  eq("briefing: race 2's grid from race 1 (REGS 2.3.3)", tt:find("Race 2: 20 minutes, grid from Race 1's result", 1, true) ~= nil, true)
  eq("briefing: the timed-race finish explained", tt:find("leader crosses the line", 1, true) ~= nil, true)
  local html = BR.html(b)
  eq("briefing: A2 works offline", html:find("data:font/woff;base64,", 1, true) ~= nil, true)
  eq("briefing: the page has every section", select(2, html:gsub("<section>", "")), #b.sections)
  local m2 = MT.new("b2", "x", ents, { raceLaps = 3, races = 2 })
  eq("briefing: a one-off meeting says so", BR.build(m2).sub, "One-off meeting (not championship)")
end

-- track-limit spots that are a mod's racing line (tlzones.lua; Snetterton T2, 2026-12-13) ------------------
do
  local TZ = require("tlzones")
  local z = TZ.new()
  eq("tl spot: one car alone is an offence, not a spot", TZ.note(z, 1, 770), nil)
  eq("tl spot: the same car again still isn't", TZ.note(z, 1, 772), nil)
  eq("tl spot: a second car at the same corner isn't yet", TZ.note(z, 2, 790), nil)
  local spot = TZ.note(z, 3, 760)
  eq("tl spot: a third different car makes it the racing line", spot ~= nil, true)
  eq("tl spot: exempt from then on, for everyone", TZ.exempt(z, 775), true)
  eq("tl spot: elsewhere on the lap still counts", TZ.exempt(z, 2000), false)
  local saved = TZ.new({ { from = 750, to = 825 } })
  eq("tl spot: saved spots apply from the start", TZ.exempt(saved, 800), true)
end

-- track limits by situation (tlzones.lua, the default since v0.6.19)
do
  local TZ, R = require("tlzones"), require("rules")
  local L, dt = 1000, 0.1
  -- one lap of a car at 25 m/s; wide(m) -> wheels beyond the kerbs there
  local function lap(u, id, wide, clean)
    for k = 0, 400 do local m = (k * 2.5) % L; TZ.sample(u, id, m, wide(m), dt, clean ~= false) end
  end
  local function at(a, b, w) return function(m) return m >= a and m < b and w or 0 end end
  local none = function() return 0 end
  local u = TZ.use(L)
  eq("tl use: nothing to learn from on your own: judged", TZ.unknown(u, 300), false)
  for id = 1, 4 do lap(u, id, at(300, 325, 2)) end
  eq("tl use: too few passes yet", TZ.unknown(u, 300), true)
  for n = 1, 9 do for id = 1, 4 do lap(u, id, at(300, 325, 2)) end end
  eq("tl use: known after enough passes", TZ.unknown(u, 300), false)
  eq("tl use: the field's usual line is allowed", TZ.isLine(u, 310, 2), true)
  eq("tl use: further out than usual isn't", TZ.isLine(u, 310, 3), false)
  eq("tl use: nor anywhere else", TZ.isLine(u, 600, 1), false)
  eq("tl use: often wide there: no sign of being forced off", TZ.common(u, 310), true)
  eq("tl use: elsewhere it is", TZ.common(u, 600), false)
  -- the old rule's trap: three cars once each
  for id = 1, 3 do lap(u, id, at(600, 625, 1)) end
  for n = 1, 15 do for id = 1, 4 do lap(u, id, none) end end
  eq("tl use: three cars once is still a mistake", TZ.isLine(u, 610, 1), false)
  -- saved and loaded
  local v = TZ.use(L, TZ.useSaved(u))
  eq("tl use: saved and loaded", TZ.isLine(v, 310, 2) and not TZ.isLine(v, 610, 1) and not TZ.unknown(v, 310), true)
  -- unlearnt when the field stops doing it
  for n = 1, 600 do for id = 1, 4 do lap(v, id, none) end end
  eq("tl use: unlearnt when the field stops", TZ.isLine(v, 310, 2), false)
  -- never more of the lap than the cap
  local w = TZ.use(L)
  for n = 1, 10 do for id = 1, 4 do lap(w, id, function(m) return (m % 50) < 25 and 1 or 0 end) end end
  eq("tl use: a limited share of the lap", TZ.lineShare(w) > 0 and TZ.lineShare(w) <= 100 * R.tlUse.maxLapShare + 0.01, true)
  -- under a yellow, in the pits, or behind the Safety Car nothing is learnt
  local x = TZ.use(L)
  for n = 1, 10 do for id = 1, 4 do lap(x, id, at(300, 325, 2), false) end end
  eq("tl use: nothing learnt under a yellow", next(x.b), nil)
  -- the shipped data loads
  local f = io.open("src/brscc_race_control/data/tracks/cadwell_park_fullcircuit_use.json")
  local rows = {}
  for r in f:read("*a"):gmatch("%[([%d%.,]+)%]") do local t = {}; for n in r:gmatch("[%d%.]+") do t[#t + 1] = tonumber(n) end; rows[#rows + 1] = t end
  f:close()
  local c = TZ.use(3601, { v = 2, b = rows })
  eq("tl use: Cadwell's shipped line", TZ.isLine(c, 2980, 2) and not TZ.isLine(c, 1200, 1) and TZ.lineShare(c) <= 20, true)
end

-- timed races (BRSCC: 20-minute qualifying, 3 x 20-minute races) -------------------------------------------
do
  local MT, RI = require("meeting"), require("raceini")
  local m = MT.new("t", "x", { { name = "Me", isPlayer = true, keys = {} } }, { qualiMinutes = 20, raceMinutes = 20, races = 3 })
  eq("timed: qualifying 20 min", MT.spec(m).minutes, 20)
  MT.recordQualifying(m, { { name = "Me", bestMs = 1, laps = 3 } }); MT.advance(m)
  local sp = MT.spec(m)
  eq("timed: a race is 20 minutes with no lap count", sp.minutes .. "/" .. sp.laps, "20/0")
  local ini = RI.parse((RI.forSession(m.entries, { "Me" }, sp)))
  eq("timed: race.ini session has DURATION_MINUTES and LAPS=0", ini.sections.SESSION_0.DURATION_MINUTES .. "/" .. ini.sections.SESSION_0.LAPS, "20/0")
  local m2 = MT.new("t2", "x", { { name = "Me", isPlayer = true, keys = {} } }, { raceLaps = 3, races = 1 })
  MT.recordQualifying(m2, { { name = "Me", bestMs = 1, laps = 3 } }); MT.advance(m2)
  eq("lap races still work (test meetings)", MT.spec(m2).laps, 3)
end

-- the season as a CM championship (cmchamp.lua) ----------------------------------------------------------------
do
  local CC = require("cmchamp")
  local season = { entries = {
    { name = "Saad Said", isPlayer = true, keys = { MODEL = "-", SKIN = "02_red" } },
    { name = "Tom Hadley", keys = { SKIN = "01_blue", NATION_CODE = "GBR", AI_LEVEL = "92", AI_AGGRESSION = "30" } },
    { name = "Liam Doherty", keys = { SKIN = "05_x", NATION_CODE = "IRL" } } } }
  local champ, missing = CC.build(season, { ["ks_silverstone-international"] = true }, { "3_clear", "1_heavy_fog", "7_heavy_clouds", "4_mid_clear" })
  eq("cm champ: the player first, as CM's PLAYER", champ.opponents[1].name, "PLAYER")
  eq("cm champ: the season's grid, names kept", champ.opponents[2].name .. "/" .. champ.opponents[3].name, "Tom Hadley/Liam Doherty")
  eq("cm champ: AI level a number (CM throws on text)", type(champ.opponents[2].aiLevel), "number")
  eq("cm champ: only installed tracks become rounds", #champ.rounds, 1)
  eq("cm champ: CM's track id", champ.rounds[1].track, "ks_silverstone-international")
  -- CM's own round counter, in step with the season (Oulton not installed here, so it isn't one of CM's rounds)
  do
    local s = { entries = season.entries, event = 4, rounds = { { event = 1, pos = { ["Saad Said"] = 3 } },
      { event = 1, pos = { ["Saad Said"] = 2 } }, { event = 2, pos = { ["Saad Said"] = 1 } }, { event = 3, pos = {} } } }
    local inst = { ["snetterton2011-300"] = true, ["doningtonpark2018-national"] = true, ["croft-croft"] = true }
    local ini = "[CHAMPS]\r\nAI_LEVEL=98\r\n\r\n[BRSCC_MX5_2026]\r\nEVENT=1\r\nPOINTS=0\r\nEVENT0=1\r\n\r\n[OTHER]\r\nEVENT=5\r\n"
    local out = CC.syncProgress(ini, s, inst)
    eq("cm progress: rounds done and the best place in each", out:match("%[BRSCC_MX5_2026%]\r\n(.*)$"), "EVENT=2\r\nPOINTS=0\r\nEVENT0=2\r\nEVENT1=0\r\n")
    eq("cm progress: other championships untouched", out:find("[CHAMPS]\r\nAI_LEVEL=98", 1, true) ~= nil and out:find("[OTHER]\r\nEVENT=5", 1, true) ~= nil, true)
    eq("cm progress: writing it twice changes nothing", CC.syncProgress(out, s, inst), out)
    eq("cm progress: no file yet", CC.syncProgress(nil, s, inst):sub(1, 16), "[BRSCC_MX5_2026]")
  end
  eq("cm champ: Silverstone's October weather as CM's sorted index (7_heavy_clouds = 3)", champ.rounds[1].weather, 3)
  eq("cm champ: the 6 circuits not installed reported", #missing, 6)
  eq("cm champ: CM's points zero (ours are official)", champ.rules.points[1] .. #champ.rules.points, "01")
  eq("cm champ: AC's jump-start penalty off (our stewards judge it)", champ.rules.jumpstart, 0)
  eq("cm champ: the calendar in the description", champ.description:find("Round 1: Snetterton 300", 1, true) ~= nil, true)
end

-- season (REGS 1.5-1.6) -------------------------------------------------------------------------------------
do
  local MT, SN, RR = require("meeting"), require("season"), require("rules")
  eq("calendar: 20 rounds", SN.firstRound(#RR.calendar) + RR.calendar[#RR.calendar].races - 1, 20)
  eq("calendar: Oulton is rounds 4-5", SN.firstRound(2), 4)
  -- Oulton Park: qualifying + 2 races (REGS 2.3.3)
  local e2 = { { name = "Me", isPlayer = true, keys = {} }, { name = "A", keys = {} } }
  local m2 = MT.new("o", "oulton", e2, { races = 2 })
  MT.recordQualifying(m2, { { name = "Me", bestMs = 1, laps = 3 }, { name = "A", bestMs = 2, laps = 3 } })
  MT.advance(m2); MT.recordRace(m2, { { name = "Me", laps = 5, finishMs = 1 }, { name = "A", laps = 5, finishMs = 2 } })
  MT.advance(m2); MT.recordRace(m2, { { name = "A", laps = 5, finishMs = 1 }, { name = "Me", laps = 5, finishMs = 2 } })
  MT.advance(m2)
  eq("meeting: Oulton has 2 races", MT.finished(m2), true)

  -- a season: event 1 (3 races) with a DSQ, then event 2 (Oulton) from m2
  local s = SN.new("2026", e2)
  local m1 = MT.new("s", "snetterton", e2, { races = 3 })
  MT.recordQualifying(m1, { { name = "Me", bestMs = 1, laps = 3 }, { name = "A", bestMs = 2, laps = 3 } })
  for k = 1, 3 do
    MT.advance(m1)
    MT.recordRace(m1, { { name = "Me", laps = 5, finishMs = 1, dsq = (k == 2) }, { name = "A", laps = 5, finishMs = 2 } })
  end
  m1.drivers.Me.penaltyPoints = 3
  SN.addMeeting(s, m1)
  eq("season: moved to event 2", SN.currentEvent(s).name, "Oulton Park International")
  SN.addMeeting(s, m2)
  local st = SN.standings(s)
  local me, a
  for _, r in ipairs(st) do if r.name == "Me" then me = r else a = r end end
  -- Me: R1 100, R2 DSQ 0, R3 100, R4 100, R5 98 -> 3 lowest droppable, DSQ round can't be dropped:
  -- drop R5 98, R1 100, R3 100 (ties by round) -> keeps R2 0 + R4 100 = 100, minus 3 pp x3 = 91
  eq("season: raw points", me.raw, 398)
  eq("season: DSQ round not dropped", me.dropped[2], nil)
  eq("season: total after drops and penalty points", me.total, 91)
  eq("season: penalty points carried", me.penaltyPoints, 3)
  eq("season: A's raw (98+100+98+98+100)", a.raw, 494)
  eq("season: 3 penalty points isn't a referral", #SN.referred(s), 0)
  s.penaltyPoints.A, s.ppEvent[2] = 12, { A = 12 }   -- all 12 at the event just finished
  eq("season: 12 penalty points -> referred (NCR Ch.2 App.12 1.6)", SN.referred(s)[1], "A")
  -- the championship window's data
  eq("history: 5 rounds held", #SN.held(s), 5)
  eq("history: each event's penalty points kept", s.ppEvent[1].Me, 3)
  local hist = SN.history(s)
  eq("history: after round 1, A leads on gross less Me's 3 penalty points x3 (100-9 < 98)", hist.pos.A[1], 1)
  local after1 = SN.standingsAfter(s, 1)
  eq("interim standings: one round held, nothing dropped from the ranking", after1[1].gross, 98)
  eq("history: a position for every round", hist.pos.A[5] ~= nil, true)
  local pp = 0
  for _, row in ipairs(SN.standingsAfter(s, 3)) do if row.name == "Me" then pp = row.penaltyPoints end end
  eq("history: event 1's penalty points apply from its rounds", pp, 3)
  local rec = SN.record(s, "Me")
  eq("record: one line per round", #rec.rounds, 5)
  eq("record: the DSQ round shows DSQ", rec.rounds[2].place, "DSQ")
  eq("record: wins (R1, R3, R4)", rec.wins, 3)
  eq("record: podiums", rec.podiums, 4)
  eq("record: the event name on each round", rec.rounds[4].eventName, "Oulton Park International")
  eq("record: dropped rounds marked", rec.rounds[1].dropped or rec.rounds[3].dropped or rec.rounds[5].dropped, true)
  eq("record: A is out of the next event (12 penalty points)", SN.record(s, "A").excluded, true)
  eq("record: nobody by that name", SN.record(s, "Nobody"), nil)
  local lim, at = SN.gridLimit({ [1] = 30, [5] = 18, [6] = 38 })
  eq("grid limit: the smallest pit lane less the Safety Car (Cadwell 18 -> 17)", lim .. "@" .. at, "17@5")
  eq("grid limit: nothing known -> none", SN.gridLimit({}), nil)
  local html = require("champpage").html(s, "test")
  eq("page: shared A2 stylesheet", html:find(require("report_style"), 1, true) ~= nil, true)
  eq("page: standings with the drivers", html:find("<h2>Standings</h2>", 1, true) ~= nil and html:find(">Me<", 1, true) ~= nil, true)
  eq("page: the calendar with each round's winner", html:find("R1 Me", 1, true) ~= nil, true)
  eq("page: the next event marked", html:find("next: Donington Park National", 1, true) ~= nil, true)
  eq("page: a referral shown (A at 12 penalty points)", html:find("referred (NCR Ch.2 App.12)", 1, true) ~= nil, true)
  local fin = { entries = { { name = "X" }, { name = "Y" } }, event = #RR.calendar + 1, finalEntrants = { X = true, Y = true },
    penaltyPoints = {}, rounds = {} }
  for r = 1, 5 do   -- X: 110, 110, 0, 0, 0 (gross 220, net 220); Y: 60 x5 (gross 300, net 120)
    fin.rounds[r] = { event = 1, final = false, points = { X = r <= 2 and 110 or 0, Y = 60 }, dsq = {}, entrants = { X = true, Y = true }, pos = {} }
  end
  local f1 = SN.standings(fin)
  eq("final standings rank by net (best rounds less the 3 lowest)", f1[1].name .. f1[1].total, "X220")
  fin.event = 2
  eq("mid-season standings rank by gross", SN.standings(fin)[1].name, "Y")
end

do -- contact judgement v2 (NCR Ch.12 App.7 1.5 / 1.8; docs/STEWARDING_V2.md)
  local CT = require("contact")
  local fwd = { x = 0, y = 0, z = 1 }
  local function car(x, z, vx, kmh, pos) return { pos = { x = x, y = 0, z = z }, vel = { x = vx, y = 0, z = kmh / 3.6 }, look = fwd, speedKmh = kmh, racePos = pos } end
  local function aft(kmh, pos, spun, off) return { speedKmh = kmh, racePos = pos, spun = spun or false, off = off or false } end
  -- nose to tail
  local v = CT.judge(car(0, 0, 0, 120, 6), car(0, 3.8, 0, 100, 5), aft(100, 6), aft(30, 6, true))
  eq("v2: rear-end that spins the car ahead -> penalty against the car behind", v.verdict .. (v.atFault or "-"), "penaltya")
  eq("v2: ...severity 3 (spun)", v.severity, 3)
  v = CT.judge(car(0, 3.8, 0, 100, 5), car(0, 0, 0, 120, 6), aft(30, 6, true), aft(100, 5))
  eq("v2: same, cars the other way round -> b responsible", v.atFault, "b")
  v = CT.judge(car(0, 0, 0, 120, 6), car(0, 3.8, 0, 100, 5), aft(110, 5), aft(98, 6))
  eq("v2: rear-end that costs the car ahead a place -> severity 2 penalty", v.verdict .. v.severity, "penalty2")
  v = CT.judge(car(0, 0, 0, 120, 6), car(0, 3.8, 0, 100, 5), aft(105, 6), aft(100, 5))
  eq("v2: rear-end, no consequence, 20 km/h closing -> warning", v.verdict, "warning")
  eq("v2: light nudge from behind, nothing happened -> NFA", CT.judge(car(0, 0, 0, 104, 6), car(0, 3.8, 0, 100, 5), aft(100, 6), aft(100, 5)).verdict, "nfa")
  v = CT.judge(car(0, 0, 0, 160, 6), car(0, 3.8, 0, 100, 5), aft(150, 6), aft(20, 9, true))
  eq("v2: high-speed punt that spins the car ahead -> severity 4", v.severity, 4)
  -- alongside
  v = CT.judge(car(0, 0, -2, 110, 4), car(-1.8, 0.5, 0, 110, 5), aft(110, 4), aft(70, 7, false, true))
  eq("v2: moved across onto a car alongside and forced it off -> penalty", v.verdict .. (v.atFault or "-"), "penaltya")
  v = CT.judge(car(0, 0, -1.5, 110, 4), car(-1.8, 0.5, 1.5, 110, 5), aft(110, 4), aft(20, 8, true))
  eq("v2: both moved together, a car spun -> racing incident, nobody responsible", v.verdict .. tostring(v.atFault), "racing_incidentnil")
  eq("v2: side touch, both held, nothing happened -> NFA", CT.judge(car(0, 0, 0, 110, 4), car(-1.8, 0.5, 0, 110, 5), aft(110, 4), aft(110, 5)).verdict, "nfa")
  -- modifiers
  local base = CT.judge(car(0, 0, 0, 120, 6), car(0, 3.8, 0, 100, 5), aft(110, 5), aft(98, 6))
  local yel = CT.judge(car(0, 0, 0, 120, 6), car(0, 3.8, 0, 100, 5), aft(110, 5), aft(98, 6), { neutralised = true })
  eq("v2: under a yellow / SC the same contact is one step more severe", yel.severity - base.severity, 1)
  local rep = CT.judge(car(0, 0, 0, 120, 6), car(0, 3.8, 0, 100, 5), aft(110, 5), aft(98, 6), { repeatA = 1 })
  eq("v2: a repeat offence this session is one step more severe", rep.severity - base.severity, 1)
  -- sanctions (REGS 4.2.2)
  eq("v2: race severity 2 -> +5 s", CT.sanction("race", 2).seconds, 5)
  eq("v2: race severity 3 -> +10 s", CT.sanction("race", 3).seconds, 10)
  eq("v2: qualifying severity 2 -> grid penalty (REGS 4.2.2)", CT.sanction("qualifying", 2).kind, "grid")
  eq("v2: severity 4 -> DSQ", CT.sanction("race", 4).kind, "dsq_session")
  eq("contact: spun = heading 90 deg off travel", CT.spun({ x = 1, y = 0, z = 0 }, { x = 0, y = 0, z = 20 }), true)
  eq("contact: not spun when crawling", CT.spun({ x = 1, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }), false)
end

do -- BRSCC Driving Standards Policy 2026
  local DS = require("standards")
  local st = DS.new()
  eq("dsp: one contact penalty -> NFA", DS.issue(st, "A", { contactPenalties = 1 }, 1), "nfa")
  eq("dsp: two in a meeting -> Yellow Warning", DS.issue(st, "A", { contactPenalties = 2 }, 1), "yellow")
  eq("dsp: Yellow alone doesn't suspend", DS.suspendedFor(st, "A", 2), false)
  eq("dsp: second Yellow of the season -> Red Warning", DS.issue(st, "A", { contactPenalties = 2 }, 3), "red")
  eq("dsp: Red -> suspended for the next meeting", DS.suspendedFor(st, "A", 4), true)
  eq("dsp: ...and back after it", DS.suspendedFor(st, "A", 5), false)
  eq("dsp: contact DSQ -> straight to Red", DS.issue(st, "B", { contactDsq = true }, 2), "red")
  eq("dsp: B suspended for event 3", DS.suspendedFor(st, "B", 3), true)

  local MT, SN = require("meeting"), require("season")
  local m = MT.new("t", "trk", { { name = "A" }, { name = "B" } }, {})
  MT.carryLedger(m, { A = { contactPenalties = 1 } })
  MT.carryLedger(m, { A = { contactPenalties = 1 }, B = { contactPenalties = 1 } })
  local rv = MT.standardsReview(m)
  eq("dsp: meeting review sums contact penalties across its races", #rv == 1 and rv[1].name .. rv[1].outcome, "Ayellow")
  local s = SN.new("s", { { name = "A" }, { name = "B" } })
  m.drivers.A.contactDsq = true
  m.results = {}
  SN.addMeeting(s, m)
  eq("dsp: season issues the Red and excludes A from the next event", table.concat(SN.excluded(s), ","), "A")
end

do -- REGS 4.2.2(iii): not classified -> grid penalty next race instead of the time penalty
  local MT = require("meeting")
  local out = MT.classifyRace({
    { name = "W", laps = 10, finishMs = 600000 },
    { name = "X", laps = 4 },                                       -- retired: not classified
    { name = "Y", laps = 3 },                                       -- retired, no conduct penalty
    { name = "Z", laps = 10, finishMs = 605000, penaltyS = 5 },     -- classified, serves the time
  })
  local drops = MT.notClassifiedGridDrops(out, { X = 5, Z = 5 })
  eq("4.2.2(iii): only the unclassified offender gets a grid drop", #drops == 1 and drops[1].name, "X")
  eq("4.2.2(iii): 3 places (OURS)", drops[1].places, 3)
end

do -- driving standards without contact (conduct.lua; NCR Ch.12 App.7 1.5, 1.7, 1.9, 1.12; App.8 2.6)
  local CD = require("conduct")
  local L, dt = 2000, 0.1
  local function mk(spline, kmh, lat, extra)
    local c = { spline = spline, lap = 1, kmh = kmh, fwdMs = kmh / 3.6, lat = lat, yawDegS = 0, off = false,
      eligible = true, calm = true }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
  end
  local function run(st, frames, fn, ctx)
    local all, t = {}, 0
    for f = 1, frames do
      t = t + dt
      local cars = fn(f, t)
      for _, e in ipairs(CD.update(st, cars, dt, { now = t, L = L, sc = ctx and ctx.sc, scLead = ctx and ctx.scLead })) do all[#all + 1] = e end
    end
    return all
  end
  local function kinds(evs) local k = {} for _, e in ipairs(evs) do k[#k + 1] = e.kind .. ":" .. e.car end return table.concat(k, ",") end
  local adv = 120 / 3.6 * dt / L

  -- weaving: car 1 defends with car 2 a car length behind, moving left, right, left on a straight
  local st = CD.new()
  local lats = { 0, -0.3, -0.3, 0.1, 0.1, -0.3, -0.3 }
  local ev = run(st, 70, function(f) local k = math.min(#lats, math.floor(f / 10) + 1)
    return { [1] = mk(0.5 + f * adv, 120, lats[k]), [2] = mk(0.5 + f * adv - 6 / L, 120, 0) } end)
  eq("conduct: weaving (a third move defending) is caught", kinds(ev), "weaving:1")
  st = CD.new()
  lats = { 0, -0.3, -0.3, 0, 0 }
  ev = run(st, 50, function(f) local k = math.min(#lats, math.floor(f / 10) + 1)
    return { [1] = mk(0.5 + f * adv, 120, lats[k]), [2] = mk(0.5 + f * adv - 6 / L, 120, 0) } end)
  eq("conduct: one move and back to the line is allowed", kinds(ev), "")

  -- forcing off: car 1 moves across onto car 2 alongside, car 2 goes off
  st = CD.new()
  ev = run(st, 30, function(f)
    local lat1 = math.min(0.4, f * 0.04)
    return { [1] = mk(0.3 + f * adv, 120, lat1), [2] = mk(0.3 + f * adv, 120, 0.5, { off = f > 12 }) } end)
  eq("conduct: forcing a car alongside off the track", kinds(ev), "forcing_off:1")
  local when = st.cars[1].squeeze.closeT
  eq("conduct: the car forced off has its reason", CD.squeezed(st, 2, when) and not CD.squeezed(st, 1, when), true)
  eq("conduct: ...but not a while later", CD.squeezed(st, 2, when + 1), false)
  -- a car drifting over with room to spare forces nobody off
  st = CD.new()
  run(st, 30, function(f) return { [1] = mk(0.3 + f * adv, 120, math.min(0.1, f * 0.04 - 0.05)), [2] = mk(0.3 + f * adv, 120, 0.6) } end)
  eq("conduct: drifting over with room to spare is no excuse", st.cars[1].squeeze ~= nil and not CD.squeezed(st, 2, st.cars[1].squeeze.t), true)
  local open = { { a = 1, b = 2 } }
  eq("contact: an open incident between two cars", require("contact").between(open, 2, 1) and not require("contact").between(open, 1, 3), true)

  -- reversing on the track
  st = CD.new()
  ev = run(st, 30, function() return { [1] = mk(0.2, 6, 0, { fwdMs = -2 }) } end)
  eq("conduct: reversing on the track", kinds(ev), "reversing:1")

  -- brake test: normal speed at 0.6 is 120; car 1 drops from 120 to 50 with car 2 8 m behind
  st = CD.new()
  for k = 0, 199 do CD.learn(st, 1, k / 200, 120) end
  ev = run(st, 12, function(f) local v = math.max(50, 120 - f * 12)
    return { [1] = mk(0.6, v, 0), [2] = mk(0.6 - 8 / L, 120, 0) } end)
  eq("conduct: brake test with a car close behind", kinds(ev), "brake_test:1")
  st = CD.new()
  for k = 0, 199 do CD.learn(st, 1, k / 200, 120) end
  ev = run(st, 12, function(f) local v = math.max(50, 120 - f * 12)
    return { [1] = mk(0.6, v, 0), [2] = mk(0.6 - 8 / L, 120, 0), [3] = mk(0.6 + 40 / L, 30, 0, { lap = 0 }) } end)   -- a lapped one
  eq("conduct: braking for slow traffic ahead is no brake test", kinds(ev), "")
  st = CD.new()
  for k = 0, 199 do CD.learn(st, 1, k / 200, (k >= 122 and k <= 126) and 40 or 120) end    -- a hairpin 20 m further on
  ev = run(st, 12, function(f) local v = math.max(50, 120 - f * 12)
    return { [1] = mk(0.6, v, 0), [2] = mk(0.6 - 8 / L, 120, 0) } end)
  eq("conduct: braking early for a hairpin is no brake test", kinds(ev), "")
  do -- a front row gridded past the line, the rest behind it: 1 s apart all the way (seen in-game, Anglesey)
    local GP2 = require("gaps")
    local g = GP2.new()
    local function at(id, p, t) GP2.update(g, id, math.max(0, math.floor(p)), p % 1, t) end
    for k = 0, 2500 do
      local t = k * 0.1
      at(1, 0.001 + t / 100, t); at(2, 0.991 - 1 + t / 100, t)
    end
    local gap = GP2.interval(g, 1, 2)
    eq("gaps: across the line on the grid", gap and math.floor(gap + 0.5), 1)
    local late = GP2.new()                                 -- AC froze at the start: the first look comes at 12 s
    for k = 120, 600 do
      local t = k * 0.1
      GP2.update(late, 1, 0, 0.001 + (t - 12) / 100, t); GP2.update(late, 2, 0, (0.991 + (t - 12) / 100) % 1, t)
    end
    local g2 = GP2.interval(late, 1, 2)
    eq("gaps: a late first look at the grid", g2 and math.floor(g2 + 0.5), 1)
    eq("gaps: nobody a lap down", select(2, GP2.interval(g, 1, 2)), 0)
  end
  st = CD.new()
  for k = 0, 199 do CD.learn(st, 1, k / 200, 45) end                  -- a hairpin: 45 km/h is normal here
  ev = run(st, 12, function(f) local v = math.max(50, 120 - f * 12)
    return { [1] = mk(0.6, v, 0), [2] = mk(0.6 - 8 / L, 120, 0) } end)
  eq("conduct: braking for a corner it always brakes for isn't a brake test", kinds(ev), "")

  -- off the track: car 1 goes off behind car 2, rejoins ahead, doesn't give it back
  st = CD.new()
  ev = run(st, 1000, function(f)
    local p1 = 0.10 + f * adv + math.min(math.max(f - 5, 0), 35) / 35 * 60 / L   -- cuts 60 m while off
    local p2 = 0.12 + f * adv
    return { [1] = mk(p1 % 1, 120, 0, { lap = 1 + math.floor(p1), off = f >= 5 and f <= 40 }),
      [2] = mk(p2 % 1, 120, 0, { lap = 1 + math.floor(p2) }) } end)
  eq("conduct: place gained off the track -> give back, then penalised a lap later", kinds(ev), "give_back:1,advantage:1")
  local function cut(frames, extra2)
    st = CD.new()
    return run(st, frames, function(f)
      local p1 = 0.10 + f * adv + math.min(math.max(f - 5, 0), 35) / 35 * 60 / L
      local p2 = 0.12 + f * adv
      return { [1] = mk(p1 % 1, 120, 0, { lap = 1 + math.floor(p1), off = f >= 5 and f <= 40 }),
        [2] = mk(p2 % 1, 120, 0, extra2(f, { lap = 1 + math.floor(p2) })) }
    end)
  end
  cut(120, function(_, e) return e end)
  eq("conduct: the car that gained owes the place (so an AI can give it back)", CD.owes(st, 1), 2)
  eq("conduct: the other car owes nothing", CD.owes(st, 2), nil)
  ev = cut(1000, function(f, e) e.eligible = f < 200; return e end)
  eq("conduct: no penalty when the other car has gone to the pits or retired", kinds(ev), "give_back:1")
  st = CD.new()
  ev = run(st, 1000, function(f)
    local back = f > 120 and math.min(f - 120, 60) / 60 * 40 / L or 0           -- lets it by: drops back 40 m
    local p1 = 0.10 + f * adv + math.min(math.max(f - 5, 0), 35) / 35 * 60 / L - back
    local p2 = 0.12 + f * adv
    return { [1] = mk(p1 % 1, 120, 0, { lap = 1 + math.floor(p1), off = f >= 5 and f <= 40 }),
      [2] = mk(p2 % 1, 120, 0, { lap = 1 + math.floor(p2) }) } end)
  eq("conduct: place given back -> no penalty", kinds(ev), "give_back:1")

  -- Safety Car: car 2 never lined up (still 60 m back): not judged yet (OURS: 2.6 "line up behind")
  st = CD.new()
  ev = run(st, 120, function(f) return { [1] = mk(0.5 + f * adv, 120, 0), [2] = mk(0.5 + f * adv - 60 / L, 120, 0) } end,
    { sc = true, scLead = 1 })
  eq("conduct: a car still catching the queue isn't judged on the gap", kinds(ev), "")
  -- car 2 lines up 15 m behind, then drops back to 60 m and stays there for 10 s
  st = CD.new()
  ev = run(st, 240, function(f)
    local g = f <= 40 and 15 or math.min(60, 15 + (f - 40))
    return { [1] = mk(0.5 + f * adv, 120, 0), [2] = mk(0.5 + f * adv - g / L, 120, 0) } end,
    { sc = true, scLead = 1 })
  eq("conduct: more than 5 car lengths behind under the Safety Car", kinds(ev), "sc_gap:2")
end

do -- Clerk calls (Race Control panel) and voided races
  local NT, MT, SN = require("neutral"), require("meeting"), require("season")
  local st = NT.newSC(3000)
  do -- NCR App.8 2.9: out until most cars are lined up
    local function field(gaps) local d, t = 0, {}; for i, g in ipairs(gaps) do d = d + g; t[i] = { spline = (0.5 - d / 1000) % 1, running = true } end return t end
    eq("sc 2.9: lined up", NT.linedUp(field({ 10, 12, 12, 12 }), 0.5, 1000), true)
    eq("sc 2.9: a straggler doesn't count against most of them", NT.linedUp(field({ 10, 12, 12, 200 }), 0.5, 1000), true)
    eq("sc 2.9: half the field still catching up", NT.linedUp(field({ 10, 12, 200, 12 }), 0.5, 1000), false)
    local function out(laps, up)
      local s2 = NT.newSC(1000)
      NT.updateSC(s2, 0.1, { started = true, clerkDeploy = true, leaderLap = 0 })
      return NT.updateSC(s2, 60, { started = true, hazards = false, leaderLap = laps, leaderSpline = 0.99, linedUp = up })
    end
    eq("sc 2.9: stays out while they line up", out(2, false), nil)
    eq("sc 2.9: in once they have", out(2, true), "lights_off")
    eq("sc 2.9: but not for ever", out(4, false), "lights_off")
  end
  do -- when the Safety Car leaves the pit exit (OURS)
    local function f(lead, others) local t = { [0] = { spline = lead, running = true } }; for i, s in ipairs(others) do t[i] = { spline = s, running = true } end return t end
    eq("sc join (2.3): clear track, it goes wherever the leader is", NT.canJoin(f(0.3, { 0.28, 0.26 }), 0.2, 3000), true)
    eq("sc join: the leader half a lap away changes nothing", NT.canJoin(f(0.7, { 0.68 }), 0.2, 3000), true)
    eq("sc join: gives way to a car about to pass the pit exit", NT.canJoin(f(0.6, { 0.19 }), 0.2, 3000), false)
    eq("sc join: ...and to one alongside", NT.canJoin(f(0.6, { 0.202 }), 0.2, 3000), false)
  end
  do -- 2.10 / 2.12, counted from the pit entry (Silverstone: 0.776 of the lap, under 2 miles)
    local function out(sp, onTrack)
      local s2 = NT.newSC(2943, 0.776)
      NT.updateSC(s2, 0.1, { started = true, clerkDeploy = true, leaderLap = 0 })
      return s2, NT.updateSC(s2, 60, { started = true, hazards = false, leaderLap = 2, leaderSpline = (sp - 0.01) % 1, linedUp = true, scSpline = sp })
    end
    local _, a = out(0.25); eq("sc 2.10: lights off half a lap before it pits", a, "lights_off")
    local _, b = out(0.6);  eq("sc 2.10: too late this time round, so another lap", b, nil)
    local _, c = out(0.95); eq("sc 2.10: not a lap early either", c, nil)
    local s3 = out(0.25)
    eq("sc 2.12: no green with the Safety Car still on the track", NT.updateSC(s3, 0.1, { started = true, leaderCrossed = true, scOnTrack = true }), nil)
    eq("sc 2.12: green once it's in", NT.updateSC(s3, 0.1, { started = true, leaderCrossed = true, scOnTrack = false }), "green")
  end
  do -- where the pit lane leaves and joins the racing line (pitexit.lua)
    local PE = require("pitexit")
    local line, pit = {}, {}
    for k = 0, 99 do line[#line + 1] = { x = k * 10, y = 0, z = 0 } end                    -- 1 km, straight
    for k = 60, 90 do pit[#pit + 1] = { x = k * 10, y = 0, z = (k < 65 or k > 85) and 2 or 12 } end
    local pos, dir = PE.find(line, pit, 7)
    eq("pit exit: the last place clear of the racing line", pos and pos.x, 850)
    eq("pit exit: facing the way the pit lane goes", dir and dir.x > 0.9, true)
    pos = PE.find(line, pit, 7, function(p) return p.x <= 800 end)
    eq("pit exit: further back if that is still on the circuit", pos and pos.x, 800)
    eq("pit entry: where it leaves the racing line", PE.entry(line, pit, 7), 0.65)
    eq("pit exit: a pit lane on the racing line has none", PE.find(line, line, 7), nil)
    local f = "\7\0\0\0\2\0\0\0" .. ("\0"):rep(8)                                      -- two points, little-endian floats
      .. "\0\0\128\63\0\0\0\64\0\0\128\191" .. ("\0"):rep(8) .. "\0\0\32\65\0\0\0\0\0\0\0\63" .. ("\0"):rep(8)
    local p = PE.parse(f)
    eq("ai path: read", p and table.concat({ p[1].x, p[1].y, p[1].z, p[2].x, p[2].z }, " "), "1 2 -1 10 0.5")
    eq("ai path: a cut-off file is refused", PE.parse(f:sub(1, 40)), nil)
  end
  eq("clerk: deploy the SC with no incident", NT.updateSC(st, 0.1, { started = true, clerkDeploy = true }), "deploy")
  eq("clerk: SC in this lap", NT.updateSC(st, 0.1, { started = true, clerkIn = true, leaderLap = 0 }), "lights_off")
  eq("clerk: green at the line", NT.updateSC(st, 0.1, { started = true, leaderCrossed = true }), "green")
  local m = MT.new("v", "trk", { { name = "A" }, { name = "B" } }, { races = 1 })
  m.session = 2
  MT.recordRace(m, { { name = "B", laps = 10, finishMs = 600000 }, { name = "A", laps = 10, finishMs = 601000 } }, true)
  eq("void: nobody scores", m.drivers.B.points + m.drivers.A.points, 0)
  eq("void: the result (and next grid order) is kept", m.results[MT.current(m).key].order[1], "B")
  local s = SN.new("s", { { name = "A" }, { name = "B" } })
  SN.addMeeting(s, m)
  eq("void: the voided race is not a championship round", s.rounds[1], nil)
  local tm = MT.new("t", "trk", { { name = "A" } }, { test = true, qualiMinutes = 3, raceLaps = 3 })
  local s2 = SN.new("s2", { { name = "A" } })
  eq("test meeting: never added to the championship", SN.addMeeting(s2, tm), false)
  eq("test meeting: the season doesn't move on", s2.event, 1)
end

-- light panels (NCR App.8 1.1, 1.6, 2.4) -------------------------------------------------------------------------
do
  local LP = require("lightpanels")
  eq("light panels: Croft has them", LP.at("croft"), true)
  eq("light panels: Cadwell Park doesn't (not confirmed)", LP.at("cadwell_park_fullcircuit"), false)
  eq("light panels: off the calendar, flags only", LP.at("ks_brands_hatch_gp"), false)
end

do
  local MT, NT, YP = require("meeting"), require("neutral"), require("yellowpass")
  local m = MT.new("q", "track", {})
  local grid = MT.recordQualifying(m, {{name="A", dsq=true, bestMs=5, laps=8}, {name="B",bestMs=10,laps=4}})
  eq("qualifying DSQ cannot take pole", grid[1], "B")
  local result = MT.classifyRace({{name="A", laps=10, finishMs=10}, {name="B", laps=10, finishMs=500000, bestMs=5},
    {name="C", laps=9, finishMs=20}})
  eq("non-classified car earns no bonus", result[2].bonus, nil)
  eq("places skip non-classified cars", result[3].place, 2)
  local n, time = redflag.countedCrossing({[7]=1020,[8]=1150},8)
  eq("counted distance", n, 7); eq("counted finish", time, 1020)
  local d = { pending={{notifiedLap=3}}, tlHoldUntilLap=5 }
  stewards.rebase(d, 5)
  eq("two laps already used before red", d.pending[1].notifiedLap, -2)
  eq("prior signal expired", d.tlHoldUntilLap, 0)
  local f = NT.newFCY()
  NT.callFCY(f)
  NT.updateFCY(f, 62, {hazards=true,stoppedOnTrack=true})
  eq("FCY holds for SC acknowledgement", f.phase, "active")
  NT.updateFCY(f, 12, {})
  NT.updateFCY(f, 32, {hazards=true})
  eq("new hazard aborts FCY green", f.phase, "active")
  local y = YP.new()
  local function places(a,b,c)
    return YP.update(y,{{spline=a,lap=1,level=1},{spline=b,lap=1,level=1},{spline=c,lap=1,level=1}},1000,1)
  end
  places(.1,.11,.12)
  eq("two separate passes", #places(.13,.11,.12), 2)
  local e = places(.115,.11,.12)
  eq("second driver can take the place back", e[1].type, "given_back")
  eq("first driver still owed", YP.target(y,1), 2)
  places(.1,.11,.12)
  eq("both returned", YP.target(y,1), nil)
  local D = require("detect")
  local st, sn = D.new(), {speed=100,wheelsOut=2}
  D.trackLimit(st,1,sn,.16); sn.speed=0; D.trackLimit(st,1,sn,.5); sn.speed=100
  eq("split excursions do not combine", D.trackLimit(st,1,sn,.16),false)
end
-- which Safety Car (sccar.lua): the choice, the XF on "auto" when installed, the BMW 1M always the fallback --------
do
  local SCC = require("sccar")
  local function have(...) local t = {}; for _, m in ipairs({ ... }) do t[m] = true end; return function(m) return t[m] == true end end
  local XF = "brscc_jaguar_xf_sportbrake_sc"
  eq("SC car: auto picks the XF when installed", SCC.pick("auto", have(XF, "bmw_1m")), XF)
  eq("SC car: auto without the XF is the BMW 1M", SCC.pick("auto", have("bmw_1m")), "bmw_1m")
  eq("SC car: the BMW chosen even with the XF installed", SCC.pick("bmw_1m", have(XF, "bmw_1m")), "bmw_1m")
  local m, over = SCC.pick(XF, have("bmw_1m"))
  eq("SC car: the XF chosen but not installed falls back to the BMW", m, "bmw_1m")
  eq("SC car: ...and says the choice was overridden", over, true)
  eq("SC car: nothing found at all still gives the BMW (it ships with AC)", SCC.pick("auto", have()), "bmw_1m")
  eq("SC car: an older saved setting (a plain model) still works", SCC.pick("bmw_1m", have("bmw_1m")), "bmw_1m")
end

-- tidy every open app window (windowpack.lua): no overlaps, our panels untouched, the road kept clear --------
do
  local WP = require("windowpack")
  local W, H = 1920, 1080
  local fixed = { { name = "BRSCC Flags", x = 650, y = 37, w = 620, h = 108 }, { name = "BRSCC Timing", x = 40, y = 859, w = 322, h = 184 } }
  local wins = {}
  for k = 1, 12 do wins[#wins + 1] = { name = "app" .. k, w = 150 + (k * 37) % 200, h = 90 + (k * 53) % 260 } end
  local pos, crowded = WP.pack(wins, fixed, W, H)
  local rects = {}
  for _, f in ipairs(fixed) do rects[#rects + 1] = { f.x, f.y, f.x + f.w, f.y + f.h, f.name } end
  local inRoad, offScreen = 0, 0
  for _, w in ipairs(wins) do
    local p = pos[w.name]
    local r = { p[1], p[2], p[1] + w.w, p[2] + w.h, w.name }
    if r[1] < 0 or r[2] < 0 or r[3] > W or r[4] > H then offScreen = offScreen + 1 end
    if r[1] < 0.75 * W and r[3] > 0.25 * W and r[2] < 0.88 * H and r[4] > 0.27 * H then inRoad = inRoad + 1 end
    rects[#rects + 1] = r
  end
  local clash
  for i = 1, #rects do for j = i + 1, #rects do
    local a, b = rects[i], rects[j]
    if a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4] then clash = a[5] .. " / " .. b[5] end
  end end
  eq("window pack: 12 other apps, none overlapping each other or our panels", clash, nil)
  eq("window pack: all on screen", offScreen, 0)
  eq("window pack: the road ahead stays clear when there's room", inRoad, 0)
  eq("window pack: nothing crowded", #crowded, 0)
  local again = WP.pack(wins, fixed, W, H)
  eq("window pack: the same windows always land in the same places", again.app3[1] .. "," .. again.app3[2], pos.app3[1] .. "," .. pos.app3[2])
  local many = {}
  for k = 1, 60 do many[#many + 1] = { name = "m" .. k, w = 400, h = 300 } end
  local _, crowd = WP.pack(many, {}, W, H)
  eq("window pack: far too many windows are reported as crowded, not lost", #crowd > 0, true)
  -- menus go in the centre, tiled; the driving apps stay out of it
  local mix = { { name = "Settings", w = 560, h = 500, zone = "centre" }, { name = "Race Control", w = 540, h = 420, zone = "centre" },
    { name = "Essentials", w = 520, h = 110 }, { name = "Delta", w = 240, h = 110 } }
  local mp = WP.pack(mix, fixed, W, H)
  local function inCentre(n, w, h) local q = mp[n]; return q[1] >= 0.15 * W and q[1] + w <= 0.85 * W and q[2] >= 0.16 * H end
  eq("window pack: menus tiled in the centre", inCentre("Settings", 560, 500) and inCentre("Race Control", 540, 420), true)
  eq("window pack: menus side by side, not on top of each other", math.abs(mp.Settings[1] - mp["Race Control"][1]) >= 560, true)
  eq("window pack: driving apps kept out of the centre", inCentre("Essentials", 520, 110) or inCentre("Delta", 240, 110), false)
end

-- audit fixes (v0.6.8) --------------------------------------------------------------------
do -- a 12-point referral costs one event, not the rest of the season (NCR Ch.2 App.12 1.6; the length is OURS)
  local SN, RR = require("season"), require("rules")
  local s = SN.new("ban", { { name = "Me", isPlayer = true }, { name = "A" }, { name = "B" } })
  local function meet(ppMe)
    local m = { results = {}, drivers = { Me = { penaltyPoints = ppMe }, A = { penaltyPoints = 0 }, B = { penaltyPoints = 0 } } }
    for k = 1, RR.calendar[s.event].races do
      m.results["race" .. k] = { rows = { { name = "B", points = 100, classified = true }, { name = "Me", points = 98, classified = true },
        { name = "A", points = 96, classified = true } } }
    end
    return m
  end
  local function out() return table.concat(SN.excluded(s), ",") end
  SN.addMeeting(s, meet(9)); eq("ban: 9 points, can race", out(), "")
  eq("sit out: refused for a driver who can race", SN.sitOut(s, "Me"), false)
  SN.addMeeting(s, meet(3)); eq("ban: 12 reached, out of the next event", out(), "Me")
  local ev, before = s.event, #SN.held(s)
  eq("sit out: the event is run without the banned player", SN.sitOut(s, "Me"), true)
  eq("sit out: on to the next event", s.event, ev + 1)
  eq("sit out: its rounds count", #SN.held(s) - before, RR.calendar[ev].races)
  local rd = s.rounds[SN.firstRound(ev)]
  eq("sit out: the banned player isn't in it and scores nothing", rd.entrants.Me == nil and rd.points.Me == nil, true)
  eq("sit out: the others finish in championship order (OURS)", rd.pos.B .. "," .. rd.pos.A, "1,2")
  eq("sit out: normal points (REGS 1.6.1)", rd.points.B .. "," .. rd.points.A, "100,98")
  eq("sit out: marked as not raced", rd.simulated, true)
  eq("ban: served, can race again", out(), "")
  eq("ban: the 12 points stay on the record", s.penaltyPoints.Me, 12)
  SN.addMeeting(s, meet(3)); eq("ban: 15 points isn't a second referral", out(), "")
  SN.addMeeting(s, meet(9)); eq("ban: 12 more is", out(), "Me")
end
do -- the next grid: retirements at the back, last to retire first (BRSCC Final Instructions 2024 s.12)
  local MT = require("meeting")
  local function rows() return { { name = "Early", laps = 2, retiredMs = 200 }, { name = "Win", laps = 10, finishMs = 1000 },
    { name = "Out", laps = 9, retiredMs = 950 }, { name = "Dsq", laps = 10, finishMs = 1001, dsq = true },
    { name = "Lapped", laps = 8, finishMs = 1050 }, { name = "Late", laps = 1, retiredMs = 400 } } end
  local function names(t) local n = {}; for _, r in ipairs(t) do n[#n + 1] = r.name end; return table.concat(n, ",") end
  eq("grid order: finishers, then reverse order of retirement", names(MT.classifyRace(rows())), "Win,Lapped,Out,Late,Early,Dsq")
  eq("live order while cars are still racing: by laps", names((MT.classifyRace(rows(), true))):sub(1, 14), "Win,Out,Lapped")
end
do -- a timed race: the leader crosses just before the time is up, and AC flags the others before it comes round again
  local MT = require("meeting")
  local cross = { L = { [6] = 1024, [7] = 1189, [8] = 1353 }, S = { [6] = 1031, [7] = 1208 }, B = { [5] = 1100, [6] = 1203 } }
  eq("timed: decided on the leader's last lap before the flag", MT.decidingLap(cross, { B = 1203, S = 1208, L = 1353 }), 7)
  eq("timed: the same before the leader is back round", MT.decidingLap(cross, { B = 1203 }), 7)
  eq("timed: the leader flagged first, as normal", MT.decidingLap({ L = { [7] = 1201 }, S = { [7] = 1205 } }, { L = 1201, S = 1205 }), 7)
  eq("timed: no flag yet", MT.decidingLap(cross, {}), nil)
  -- A leads at lap 7 and B passes it on the lap only they were allowed; C is flagged a lap earlier, 19 s behind A
  local c2 = { A = { [7] = 1189, [8] = 1353 }, B = { [7] = 1190, [8] = 1351 }, C = { [7] = 1208 } }
  local res = MT.timedResult(c2, { A = 1353, B = 1351, C = 1208 }, { A = 8, B = 8, C = 7 })
  eq("timed: the last-lap pass counts", res.B.time .. "," .. res.A.time .. "," .. res.C.time, "1189,1191,1208")
  eq("timed: all on the deciding lap, so a penalty counts", res.A.lap + res.B.lap + res.C.lap, 21)
  local mid = MT.timedResult(c2, { C = 1208 }, { C = 7 })
  eq("timed: still on the extra lap", mid.A.pending == true and mid.A.time == 1189, true)
  local rows = {}
  for id, r in pairs(res) do rows[#rows + 1] = { name = id, laps = r.lap, finishMs = r.time * 1000, penaltyS = id == "B" and 30 or 0 } end
  local order = {}
  for _, r in ipairs(MT.classifyRace(rows)) do order[#order + 1] = r.name end
  eq("timed: +30 s drops the winner behind everyone", table.concat(order, ","), "A,C,B")
end
do -- two Case B red flags: the second roll-back leaves part 1's counted breaches alone (NCR App.6 9.1f)
  local d = stewards.newDriver("2red")
  for _, lap in ipairs({ 1, 3, 5 }) do stewards.trackLimits(d, { session = "race", lap = lap }) end
  eq("2 reds: nothing removed by the first", stewards.rollBackTrackLimits(d, 6), 0)
  stewards.rebase(d, 6)
  stewards.trackLimits(d, { session = "race", lap = 2 })          -- #4 in part 2, on a lap the second red removes
  eq("2 reds: only part 2's own breach removed", stewards.rollBackTrackLimits(d, 2), 1)
  eq("2 reds: part 1's +5 s and count stand", d.timePenaltyS .. "/" .. d.trackLimits, "5/3")
end

-- the Safety Car's light bar (lightbar.lua): the flash pattern
do
  local LB = require("lightbar")
  local seen, together, most, dark = {}, true, 0, 0
  for n = 0, 1599 do
    local t, lit = n / 1000, 0
    for k = 1, LB.LENSES do
      if LB.lit(k, t) then lit = lit + 1; seen[k] = (seen[k] or 0) + 1 end
      if LB.lit(k, t) ~= LB.lit(k <= 4 and 1 or 5, t) then together = false end
    end
    most = math.max(most, lit)
    if lit == 0 then dark = dark + 1 end
  end
  eq("light bar: all eight lenses flash", #seen, 8)
  eq("light bar: each half flashes as one", together, true)
  eq("light bar: one half at a time", most, 4)
  eq("light bar: both halves lit for as long", math.abs(seen[1] - seen[8]) <= 2, true)
  eq("light bar: it goes dark between flashes", dark > 0, true)
  eq("light bar: the pattern repeats", LB.lit(1, 0.05) and LB.lit(1, 0.05 + LB.periodS * 3), true)
end

-- race control's own chequered flag (raceend.lua)
do
  local RE = require("raceend")
  local function run(steps)                       -- steps: { leftMs, laps of car 0, 1, 2 [, car that is out] }
    local st, log = RE.new(), {}
    for _, p in ipairs(steps) do
      local cars = {}
      for i = 0, 2 do cars[i] = { lap = p[i + 2], running = p[5] ~= i } end
      local f = {}
      local got = RE.update(st, cars, p[1])
      for i = 0, 2 do if got[i] then f[#f + 1] = i end end
      log[#log + 1] = table.concat(f, "+")
    end
    return table.concat(log, "|")
  end
  eq("race end: no flag while there is time left", run({ { 9000, 5, 5, 4 }, { 5000, 6, 6, 4 }, { 1, 6, 6, 5 } }), "||")
  eq("race end: a lapped car crossing first doesn't end it", run({ { 0, 9, 9, 7 }, { -1, 9, 9, 8 }, { -2, 10, 9, 8 }, { -3, 10, 10, 8 }, { -4, 10, 10, 9 } }), "||0|1|2")
  eq("race end: the leader may change on the last lap", run({ { 0, 9, 9, 9 }, { -1, 9, 10, 9 }, { -2, 10, 10, 9 } }), "|1|0")
  eq("race end: a lapped leader's retirement hands it to the next", run({ { 0, 9, 8, 7 }, { -1, 9, 8, 7, 0 }, { -2, 9, 8, 8, 0 }, { -3, 9, 9, 8, 0 }, { -4, 9, 9, 9, 0 } }), "|||1|2")
  eq("race end: two cars over the line together both finish", run({ { 0, 9, 9, 8 }, { -1, 10, 10, 8 } }), "|0+1")
  eq("race end: crossing as the time runs out isn't the finish", run({ { 100, 9, 9, 8 }, { 20, 10, 9, 8 }, { -5, 10, 9, 8 }, { -9, 10, 10, 8 }, { -20, 11, 10, 8 } }), "||||0")
  eq("boards: a finished car keeps its place on the cool-down lap", RE.before({ laps = 10, time = 5000 }, { laps = 10, time = 5400 })
    and not RE.before({ laps = 10, time = 5400 }, { laps = 10, time = 5000 }), true)
  eq("boards: a car still racing is behind the finishers on its lap, ahead of the lapped", RE.before({ laps = 10, time = 5000 }, { laps = 9.8 })
    and RE.before({ laps = 9.8 }, { laps = 9, time = 5100 }), true)
  eq("cool-down: the AI slows progressively from the line", RE.coolKmh(0) .. " " .. RE.coolKmh(300) .. " " .. RE.coolKmh(600) .. " " .. RE.coolKmh(2500), "140 120 100 100")
  eq("cool-down: an AI car close behind another drops back", RE.followKmh(10, 100), 85)
  eq("cool-down: with room it keeps its pace", RE.followKmh(40, 60) == math.huge and RE.followKmh(nil, nil) == math.huge, true)
  eq("cool-down: never so slow that it stops", RE.followKmh(6, 0), 25)
  eq("parked: a countdown to the next race", RE.parked("Race 2", 41.2).title, "RACE 2 IN 42 S")
  eq("parked: told what to do when it doesn't load by itself", RE.parked("Race 2").line1, "Continue from the Race Control window")
  eq("parked: the last race says so", RE.parked(nil).title, "MEETING COMPLETE")
  eq("cool-down: over in the pit lane", RE.home(true, 0, 40), true)
  eq("cool-down: not while driving round", RE.home(false, 3, 90), false)
  eq("cool-down: over when stopped or far too slow", RE.home(false, 20, 60) and RE.home(false, 0, 300), true)
  local RI, MT = require("raceini"), require("meeting")
  local ini = RI.parse((RI.forSession({ { name = "Me", isPlayer = true, keys = {} } }, {}, { name = "Race 1", type = 3, laps = 0, minutes = 20, raceLaps = 0, overtime = 15 }))).sections.SESSION_0
  eq("race.ini: AC gets the longer race and the real length is kept", ini.DURATION_MINUTES .. "/" .. ini.BRSCC_RACE_MINUTES, "35/20")
  ini = RI.parse((RI.forSession({ { name = "Me", isPlayer = true, keys = {} } }, {}, { name = "Q", type = 2, minutes = 15 }))).sections.SESSION_0
  eq("race.ini: qualifying is untouched", tostring(ini.DURATION_MINUTES) .. tostring(ini.BRSCC_RACE_MINUTES), "15nil")
  local out = require("raceout").build({ track = "a-b", session = "Race 3", minutes = 20, cars = { { name = "Me" }, { name = "A" }, { name = "B" } },
    order = { 1, 0, 2 }, cross = { [0] = { 61000, 120500 }, [1] = { 60000, 119000 }, [2] = { 64000 } } })
  local s = out.sessions[1]
  eq("race_out: the official order, laps and lap times", table.concat(s.raceResult, ",") .. " " .. table.concat(s.lapstotal, ",") .. " " .. s.laps[2].time, "1,0,2 2,2,1 59500")
  eq("race_out: each car's best lap", #s.bestLaps .. " " .. s.bestLaps[1].time, "3 59500")
end

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
