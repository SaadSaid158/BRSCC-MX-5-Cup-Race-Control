-- rules.lua: every number the race control uses, with its source.
-- "REGS" = 2026 BRSCC Mazda MX-5 Championship Sporting & Technical Regulations (27 Mar 2026).
-- "NCR"  = Motorsport UK National Competition Rules 2026.
-- "OURS" = our own design choice where the rules leave it open (approved, or flagged for review).
-- Pure data: no CSP API calls in this file.

local R = {}

-- Scoring --------------------------------------------------------------------
R.points = {
  first = 100,              -- REGS 1.6.1: P1 = 100
  step = 2,                 -- REGS 1.6.1: decreasing by 2 per place
  floor = 0,                -- OURS: never award negative race points (P51+ in theory)
  fastestLap = 1,           -- REGS 1.6.1: +1, not if set while breaching NCR Ch.12 App.7 Art.1.6
  dropLowest = 3,           -- REGS 1.6.2: best totals less 3 lowest scores
  penaltyPointMultiplier = 3, -- REGS 4.2.4: 3 champ points per penalty point, may go negative
}

-- Penalty points per penalty type: NCR Ch.2 App.12 Art.1.5 (Art.1.4 for SG/DT)
R.penaltyPoints = {
  verbal_warning = 0,
  reprimand = 2,
  time = 3, grid = 3, place = 3, fine = 3,
  drive_through = 0, stop_go = 0,           -- Art.1.4: no points, no appeal (incl. when converted to time)
  dsq_session = 4,                          -- DSQ from practice / heat / race
  dsq_event = 6,
}

-- Penalty limits ---------------------------------------------------------------
R.maxTimePenaltyS = 60                      -- NCR Ch.2 Annexe A Art.1.3a: up to 1 minute
R.maxPlacePenalty = 10                      -- NCR Ch.2 Annexe A Art.1.3a / REGS 4.2.2 (grid, quali)
R.serveWithinLaps = 3                       -- NCR Ch.12 App.10 Art.2.1: <= 3 complete laps after the board
R.lateConversion = {                        -- NCR Ch.12 App.10 Art.2.1(l)
  lastLaps = 5,                             -- imposed in the last 5 laps ...
  lastMinutes = 10,                         -- ... or the last 10 min of a timed race ...
  timeS = 30,                               -- ... becomes 30-60 s added to elapsed time. OURS: 30 s
}
R.unservedPenalty = "dsq_session"           -- OURS: NCR only says "further penalties incl. DSQ"

-- Our penalty values (NCR Annexe A gives no table, only the 60 s / 10 place cap) ----
-- NCR Ch.12 App.7 Art.1.11 (races). Replaces the handoff's 3-warnings ladder.
-- A breach = any part of any tyre contact patch beyond the kerb's outer edge (Art.1.6b).
-- The driver must have been shown the previous step's signal before the next step applies.
R.trackLimitsLadder = {
  [1] = { action = "none" },
  [2] = { action = "warning", flag = "black_white" },
  [3] = { action = "time", seconds = 5 },
  [4] = { action = "time", seconds = 10 },        -- "a further 10 s" (cumulative: 15 s total)
  [5] = { action = "drive_through" },             -- in addition to the time penalties
  [6] = { action = "black" },                     -- DSQ via black flag
}
R.trackLimitsQualifying = "delete_lap"            -- NCR Ch.12 App.7 Art.1.11(a)
-- Track-limit spots that are really a mod's racing line (tlzones.lua). OURS: the regs have no such case; three
-- different cars breaching within ~75 m make it the line, not an offence, for everyone from then on.
-- ("lenient" in Settings; marginM and carsToLearn serve both)
R.tlZones = { bucketM = 25, marginM = 10, carsToLearn = 3 }
-- The default, "situation": judged on how the AI field really uses the circuit. All OURS, set on the 2026-12-22 test
-- season (22 sessions, 6 circuits) by replaying its excursions: a higher share black-flagged most of the field at
-- Cadwell and Oulton, since AC's AI can't tidy itself up after a warning as a driver would.
R.tlUse = {
  bucketM = 25,
  minPasses = 20,       -- AI passes seen at a point before it can be judged there (just over a lap of a 16-car field)
  lineShare = 0.04,     -- wide on this share of passes = the circuit's line...
  depthShare = 0.95,    -- ...as many wheels wide as this share of those passes; further out is a breach
  maxLapShare = 0.20,   -- never more of the lap than this (the most used spots win)
  commonShare = 0.10,   -- wide this often without help: being off here doesn't show a car was forced off
  memory = 600,         -- passes remembered per point: older ones fade, so a spot can be unlearnt
}
-- NCR Ch.12 App.6 Art.9.1(f): breaches on laps discounted by a red-flag roll-back don't count.
-- Contact judgement (contact.lua): how the evidence maps to NCR Ch.12 App.7 1.5 / 1.8. All OURS:
-- Motorsport UK publishes no formula for a clerk's judgement.
R.contact = {
  settleS = 4,             -- OURS: "under investigation": the consequence is judged this long after the contact
  decideAfterS = 12,       -- OURS: the decision is announced this long after the contact (within a lap)
  significantOverlap = 0.25, -- OURS: share of a car length alongside that earns racing room (MSUK: "significant
                           --       overlap", judged in the circumstances; no fixed BRSCC figure)
  inLineM = 1.4,           -- OURS: nose to tail = less than that overlap and this close across the road
  lightTouchKmh = 8,       -- OURS: a contact with no consequence under this closing speed is NFA
  highImpactKmh = 50,      -- OURS: closing this fast with a consequence = severity 4 (dangerous)
  movedMs = 1.0,           -- OURS: lateral speed towards the other car = moved across
  heldMs = 0.4,            -- OURS: under this = held its line
  minHurtKmh = 40,         -- OURS: a speed loss only counts above this
  hurtSpeedFraction = 0.5, -- OURS: lost half its speed = forced off / lost the place
  spinMinMs = 4,           -- OURS: yaw only counts as a spin above this speed
  spinCos = 0.5,           -- OURS: heading over 60 deg off the direction of travel = spun
  pairWindowS = 10,        -- OURS: one incident per pair of cars inside this window (a car nudging another)
  -- Sanction by severity (1-4) and session. REGS 4.2.2: qualifying -> grid penalty (up to 10 places), race ->
  -- time penalty (NCR Ch.2 Annexe A: up to 60 s). The steps are OURS: the regs leave the size to the CoC.
  sanctions = {
    race = { { kind = "warning" }, { kind = "time", seconds = 5 }, { kind = "time", seconds = 10 }, { kind = "dsq_session" } },
    qualifying = { { kind = "warning" }, { kind = "grid", places = 3 }, { kind = "grid", places = 5 }, { kind = "dsq_session" } },
    practice = { { kind = "warning" }, { kind = "reprimand" }, { kind = "reprimand" }, { kind = "dsq_session" } },
  },
  -- REGS 4.2.2(iii): a race offender who isn't classified gets a grid penalty in the next race instead
  notClassifiedGridPlaces = 3,  -- OURS: the size of that penalty
}
-- BRSCC Driving Standards Policy 2026 (standards.lua). The policy leaves "below the expected level" and
-- the review panel's outcome to the Organisers; these are our reading.
R.dsp = {
  yellowAfterContactPenalties = 2,  -- OURS: two contact penalties in one meeting = below the expected level
  redSuspendEvents = 1,             -- OURS: the panel suspends membership for the next meeting
}
R.jumpStart = { action = "time", seconds = 10, penaltyPoints = 0 }  -- NCR Ch.12 App.6 Art.7-8
R.code60OvertakeTimeS = 60                  -- NCR Ch.12 App.8 Art.3.9: "1 minute or more"

-- Speeds / procedures ------------------------------------------------------------
R.pitLimitKmh = 60                          -- REGS 2.7.4 (NCR Ch.12 App.11 Art.3.6.a)
-- Offences the regs define but give no set penalty for: the stewards' decision is OURS (within NCR Ch.2
-- Annexe A 1.3: up to 60 s; a time penalty carries 3 penalty points, App.12 1.5). Outside races: a reprimand.
R.offences = {
  pitSpeeding = { kind = "time", seconds = 5 },    -- OURS: REGS 2.7.4 limit, no set penalty
  ignoredBlue = { kind = "time", seconds = 5 },    -- OURS: NCR App.8 1.7c / App.7 1.5, no set penalty
  cooldownPass = { kind = "time", seconds = 5 },   -- OURS: REGS 2.8 II, no set penalty
  neutralSpeeding = { kind = "time", seconds = 10 },
  extraCrossing = { kind = "time", seconds = 5 },  -- OURS: crossing the line again after the flag (REGS 2.3.5 / 2.4.3), no set penalty -- OURS: over the Code 60 / FCY limit (NCR App.8 3.5 / 4.5)
}
-- Driving standards without contact (conduct.lua). All OURS: the NCR describes the offences, not the measure.
R.conduct = {
  defendM = 15,            -- a car this close behind = being attacked (weaving check)
  straightYawDegS = 4,     -- turning slower than this = on a straight
  moveLat = 0.25,          -- a lateral move of this share of the half-width (-1..1 across the track)
  maxMoves = 2,            -- one defensive move plus the move back to the line are allowed; a third = weaving
  alongsideLat = 0.6,      -- this close across the track (half-widths) and overlapping = alongside
  squeezeLatS = 0.25,      -- moving across onto a car alongside this fast (half-widths per second)
  excuseLat = 0.35,        -- a track-limits excuse (App.7 1.6) needs more: this close (about half a metre between the
  excuseWithinS = 0.75,    -- doors) and this recently. Any car drifting over nearby excused 24 of 41 at Silverstone
  squeezeWindowS = 2,      -- ...and it goes off within this long = forced off
  brakeWindowS = 1.0,      -- braking measured over this window
  brakeTestBehindM = 20,   -- a car this close behind
  brakeTestCornerM = 60,   -- ...or a corner this close ahead that it normally slows as much for (braking a bit early)
  brakeTestAheadM = 80,    -- ...unless there was slow traffic this close ahead to brake for
  brakeTestDropKmh = 35,   -- speed lost in the window
  brakeTestFraction = 0.6, -- ...ending below this share of the car's own normal speed there
  brakeTestMinKmh = 30,    -- ...but still moving: a car that stops dead has a problem, it isn't brake-testing
  reverseMs = 1.5,         -- moving backwards faster than this
  reverseForS = 2,         -- ...for this long
  offMinS = 0.5,           -- off the track this long counts as an excursion (rejoin / advantage)
  rejoinWindowS = 3,       -- after rejoining, a car behind braking hard within this = unsafe rejoin
  rejoinBehindM = 60,
  rejoinBrakeKmh = 25,
  rejoinFraction = 0.75,   -- ...and slowed below this share of its normal speed there
  giveBackWithinM = 200,   -- an AI car lifts to give a place back while the other car is this close behind
  advantageM = 100,        -- cars up to this far ahead when it went off are checked for places gained
  scGapToleranceM = 5,     -- 5 car lengths plus this
  scClosingMs = 1,         -- not closing faster than this
  scGapForS = 10,          -- for this long
}
R.pitSpeeding = { toleranceKmh = 2, overForS = 0.5, exitGraceM = 120, entryGraceM = 80, aiMarginKmh = 3 }   -- OURS: over the limit by this, this long = speeding; not in the first 80 m after the pit-lane entry or the last 120 m before the exit; the AI runs 3 km/h under
R.cooldownStoppedKmh = 20                   -- OURS: REGS 2.8 "stay behind any competitor ahead": a finished car below this is stopped, not a car to stay behind
R.code60Kmh = 60                            -- NCR Ch.12 App.8 Art.3.5
R.fcyKmh = 80                               -- NCR Ch.12 App.8 Art.4.5
R.scMaxGapCarLengths = 5                    -- NCR Ch.12 App.8 Art.2.6
R.carLengthM = 4.0                          -- an NA MX-5 is 3.97 m
R.scLightsOffLapFraction = function(trackLengthM)  -- NCR Ch.12 App.8 Art.2.10
  return (trackLengthM >= 3218.7) and 0.25 or 0.5 -- 2 miles
end
R.minQualifyingLaps = 3                     -- REGS 2.3.2
R.penaltyPointReferral = 12                 -- NCR Ch.2 App.12 1.6: 12 points in 12 months -> National Court.
                                            -- In this championship: excluded from the next event (agreed reading),
                                            -- that one only; every further 12 points is a new referral (OURS)

-- Race classification, NCR Ch.12 App.9 Art.1.11: at least 80% of the winner's laps (decimals
-- disregarded), crossing the finish line (not in the pit lane) under own power within 4 minutes of the winner.
R.classification = { minFraction = 0.8, afterWinnerS = 240 }

-- Meeting flow (OURS): qualifying is over once the clock has run out and every car has crossed the line
-- once more or is in the pit lane, at most this long after time; AC never signals it to Lua apps.
R.qualiOverAfterS = 180
-- After a session is recorded the meeting moves on by itself (AC's results screen and replay hide app
-- windows, so a Continue button can't be reached): like a timetable calling the next session.
R.overtimeMin = 15                          -- OURS: minutes AC's race runs on past ours, so it never ends it (raceend.lua): the last lap,
                                            -- the 4 minutes of App.9 1.11 and a cool-down lap, at the longest circuit
R.cooldownMaxS = 300                        -- OURS: the next session isn't held longer than this for the driver's cool-down lap
R.cooldownStopS = 20                        -- OURS: stopped this long on the cool-down lap = not coming back to the pits
R.finishSettleS = 1  -- OURS: AC can call a car finished a frame before it counts its last lap: wait this long for the lap
R.saveRetryS = 5  -- OURS: back off after a failed results write
R.meetingAutoContinueS = 60

-- Safety Car, NCR Ch.12 App.8 Art.2 (M3). AC has no SC car: race control runs a virtual one by
-- pacing the leader and queueing the field (the AI caps the yellows already use).
-- OURS: an AI car stuck right behind one that has stopped steers round it (AC's own AI waits behind it for good)
R.goRound = { withinM = 50, belowKmh = 40, offset = 0.6 }
R.marshal = { recoverAfterS = 60, queueM = 60 }     -- OURS: a car stopped on track this long is recovered (not one queued within 60 m behind another); it can't rejoin (REGS 2.4.2)
R.sc = {
  deployAfterS = 12,          -- OURS: a car stopped ON track (double yellow) this long -> the CoC deploys the SC (AC sweeps a stopped AI car into its box after ~20 s)
  clearForS = 10,             -- OURS: all hazards gone this long -> the SC can come in
  minLaps = 1,                -- OURS: at least one full lap
  -- NCR App.8 2.9: out at least until most cars are lined up behind it. OURS: "most" and "lined up"
  linedUpShare = 0.75,        -- this share of the cars still running...
  linedUpGapM = 40,           -- ...each this close to the car in front, all the way back from the Safety Car
  maxWaitLaps = 4,            -- a car that can't keep up doesn't hold everyone out longer than this
  paceKmh = 100,              -- OURS: Safety Car pace
  lightsWindow = 0.1,         -- OURS: lights off within this much of a lap after the 2.10 point, or it waits another lap
  gatherKmh = 70,             -- OURS: ...and until most of the field has lined up behind it, so they can catch up
  catchUpKmh = 140,
  -- the queue behind the SC (ai.lua M.queueCap). All OURS, to tune in-game:
  queue = { targetM = 10, catchUpFromM = 60, gainKmhPerM = 1.5, belowKmh = 30, aboveKmh = 25, tooCloseM = 4,
    approachMs2 = 1.5 },      -- how hard a car catching the queue slows: about what lifting off gives
  extraGrip = 1.0,            -- OURS: the SC's AI grip (AC gives AI 120%): at MX-5 cornering pace so it doesn't
                              -- pull away from the queue in every corner (setExtraAIGrip; 1 = normal)
  lightsHz = 1.25,            -- OURS: light bar flash rate while the SC's lights are on (ac.highlightCar)
  boardKmh = 120,             -- OURS: the field's pace once the SC boards are out, before the SC has joined
  releaseLeadM = 250,         -- OURS: the SC leaves the pit lane when the leader is this far from its place
  -- App.8 2.3: it joins on the order, "regardless of where the Race leader is". OURS: it only gives way to a car about to
  -- pass the pit exit (this far behind it) or just past it, as any car joining from the pit lane has to
  joinClearM = 75, joinAheadM = 15,
  joinedKmh = 50,             -- OURS: up to speed on the track; nobody is waved by before that
  leaderS = 1,                -- OURS: a new leader counts for the Safety Car after this long (see neutral.lua, M.leader)
  releaseMaxS = 90,           -- OURS: ...or after this long whatever happens           -- OURS: cars behind the queue may close up to it this fast, no overtaking
  outLapKmh = 110,
  exitAcross = 1.25,          -- OURS: ...and beyond the edge of the circuit (0 = middle, 1 = edge), never on the live track
  exitM = 7,                  -- OURS: it waits at the end of the pit lane, where that is still this far from the racing line
  laneS = 1.5,                -- OURS: this long in the pit lane after a Safety Car period, then back to the pit exit
  minFuelL = 10, fuelL = 30,  -- OURS: topped up to fuelL under minFuelL (AC leaves it 1 litre after its pit stop)
  -- OURS: let the field clear before the initial trip to the pits. No teleport on lap zero.
  staging = { delayS = 6, followM = 60, minKmh = 20, gainKmhPerM = 1.5 },
  -- Waving cars by (NCR App.8 2.7: cars between the SC and the leader are waved past it). OURS: how the AI
  -- does it in AC (physics.setAISplineOffset): the SC keeps to one side at waveKmh, the waved car takes the other
  waveBy = true,              -- wave by any car between the SC and the leader
  releaseAtOnce = true,       -- true = SC out the moment it's called, cars ahead of the leader waved by (NCR App.8
                              -- 2.7; verified in-game 2026-12-01); false = OURS: held until the leader is near
  waveStraights = { 250, 180, 120 },  -- OURS: only on a straight at least this long ahead of the SC (the longest the
  waveBendDeg = 12,                   -- circuit has); "straight" = no more than this change of direction
  waveStartM = 40,            -- OURS: a non-leader within this behind the SC is waved by
  waveSideOffset = 0.5,       -- OURS: the SC keeps this far to the other side while a car goes by (-1..1), on the circuit
  waveKmh = 60,               -- OURS: the SC's pace while a car goes by
  wavePassKmh = 100,          -- OURS: the waved car's pace past the SC
  waveIncidentM = 500,        -- OURS: nobody is waved by with the incident this close ahead (two were sent into the stopped car)
  waveClearM = 40,            -- OURS: waved car this far ahead of the SC -> back to its line, round to the queue
  waveOffset = 0.7,           -- OURS: lateral offset (-1..1) each side while passing
  waveMaxS = 25,
  roundKmh = 110,             -- OURS: NCR App.8 2.7 / 2.8 "reduced" / "appropriate" speed for a waved car or a
                              -- pit-lane rejoiner going round to the back of the queue (not catch-up pace)
  pitExitBeforeM = 200,       -- OURS (2.8): the pit exit is closed while the queue is this far before it ...
  pitExitAfterM = 30,         -- ... or until it is this far past              -- OURS: give up on a wave-by after this long
  holdS = 60,                 -- OURS: the SC's wait in the pit lane is renewed in steps of this (AC forced-braking counter)            -- OURS: the SC's lap 1 behind the field, then into its box (AC can't park it sooner)
}

-- Code 60, NCR Ch.12 App.8 Art.3 (a per-event option in the Final Instructions). Speed: R.code60Kmh;
-- passing before the green: R.code60OvertakeTimeS. Safety Car lights-off point: R.scLightsOffLapFraction.
R.code60 = {
  countdownS = 15,            -- 3.2: at least 15 s, then 5-4-3-2-1 Code 60
  toleranceKmh = 5,           -- OURS: speed allowed over 60 before it counts
  overForS = 2,               -- OURS: ... for this long
  aiSlowBeforeS = 5,          -- OURS: the AI is capped from the 5-4-3-2-1 boards (3.2), not only once it's on
  slowingKmhS = 2,             -- OURS: a car losing at least this many km/h per second is slowing, not speeding
                              -- (AC's AI coasts down to a new top speed: 15-20 s from full speed, seen in-game)
  slowDownS = 6,              -- OURS: time to brake down to 60 once it's on before speeding counts (in-game the
                              -- whole field was penalised 2 s after the board: nobody gets from 160 to 60 that fast)
  greenCountdownS = 30,       -- 3.7: "prepare to go green in less than 30 s"
}

-- Full Course Yellow, NCR Ch.12 App.8 Art.4 (speed: R.fcyKmh = 80, 4.5). Like Code 60 it's a per-event
-- option: the BRSCC regs name only the Safety Car (REGS 2.12), the rest come from the Final Instructions.
R.fcy = {
  escalateAfterS = 60,        -- OURS (4.12 lets the CoC escalate): the stopped car still there this long -> SC
  toleranceKmh = 5,           -- OURS: as Code 60
  overForS = 2,               -- OURS
  slowDownS = 6,              -- OURS: as Code 60
}
-- Which neutralisation an event uses (Settings): "sc" (REGS 2.12, default), "code60" or "fcy".
R.neutralDefault = "sc"

-- Blue flags, NCR Ch.12 App.8 1.7 b/c and App.7 1.5 (the BRSCC regs are silent).
R.blue = {
  stationaryGapS = 2.0,     -- OURS: a lapping car within this (seconds behind) -> stationary blue ("close behind")
  wavedGapS = 0.8,          -- OURS: within this -> waved blue ("trying to pass")
  ignoredPosts = 3,         -- OURS: a waved blue shown at this many posts without letting the car by -> penalised
  yieldFactor = 0.9,        -- OURS: a lapped AI under a waved blue lifts to this share of its speed
}
-- 2026 calendar, REGS 1.5 (7 events, 20 rounds). track: AC folder/layout when the circuit is installed.
-- races: REGS 2.3.3, qualifying + 3 races per event, Oulton Park 2. final: the last event (REGS 1.6.2).
-- lightPanels: marshal light panels (NCR App.8 1.1, lightpanels.lua). Silverstone and Donington had them before
-- 2022; Snetterton, Oulton Park and Croft were in the 2022 Motorsport UK / BMT rollout. Cadwell Park and Anglesey:
-- not confirmed, so flags only (OURS until known).
R.calendar = {
  { name = "Snetterton 300", date = "18-19 Apr", races = 3, track = "snetterton2011_300", lightPanels = true, cm = "snetterton2011-300" },
  { name = "Oulton Park International", date = "9 May", races = 2, track = "rt_oulton_park_international22", lightPanels = true,
    cm = "rt_oulton_park-international22" },   -- the current International (no second chicane), not the older "Hislops"
  { name = "Donington Park National", date = "6-7 Jun", races = 3, track = "doningtonpark2018_national", lightPanels = true,
    cm = "doningtonpark2018-national" },
  { name = "Croft", date = "11-12 Jul", races = 3, track = "croft", lightPanels = true, cm = "croft" },
  { name = "Cadwell Park", date = "8-9 Aug", races = 3, track = "cadwell_park_fullcircuit", lightPanels = false, cm = "cadwell_park-fullcircuit" },
  { name = "Anglesey International", date = "12-13 Sep", races = 3, track = "angleseynew_angleseyinternational", lightPanels = false,
    cm = "angleseynew-angleseyinternational" },
  { name = "Silverstone International", date = "10-11 Oct", races = 3, final = true, track = "ks_silverstone_international", lightPanels = true,
    cm = "ks_silverstone-international" },
}
-- cm: the round's track as Content Manager names it (track folder-layout), filled in as each circuit is installed.

-- Conditions for each round (OURS: the regs set none): typical UK weather for the month, AC weather names, air in C.
R.conditions = {
  { weather = "6_mid_clouds", ambient = 12 },    -- Snetterton, April
  { weather = "5_light_clouds", ambient = 15 },  -- Oulton Park, May
  { weather = "3_clear", ambient = 19 },         -- Donington, June
  { weather = "4_mid_clear", ambient = 20 },     -- Croft, July
  { weather = "3_clear", ambient = 21 },         -- Cadwell Park, August
  { weather = "5_light_clouds", ambient = 16 },  -- Anglesey, September
  { weather = "7_heavy_clouds", ambient = 12 },  -- Silverstone, October
}
-- Time of day for each session (OURS, like a club timetable): qualifying in the morning, the races through the day.
R.sessionTimes = { qualifying = 10.0, race1 = 12.5, race2 = 14.5, race3 = 16.0 }
-- AC's sun angle for a time of day: 0 at 13:00, 16 degrees an hour (seen: -48 = 10:00, -40 = 10:30).
function R.sunAngle(hours) return (hours - 13) * 16 end

-- The season as a Content Manager championship (cmchamp.lua). The 2026 regs set no session lengths (each event's
-- Final Instructions do); BRSCC's own series page gives the format: "a 20-minute qualifying session, followed by
-- 3 x 20-minute races" (brscc.co.uk/formulae/mazda-mx-5-championship), matched by the 2025 Croft timetable.
R.championship = {
  name = "BRSCC Mazda MX-5 Championship 2026",
  car = "brscc_mazda_mx5_na_2026",   -- the championship car (the project's MX-5 NA mod)
  qualiMinutes = 20,                 -- BRSCC series format (above)
  raceMinutes = 20,                  -- BRSCC series format: timed races, ended at the line after the time
  raceLaps = 10,                     -- OURS: CM's championship launch needs a lap count; race control's races are timed
  weather = "4_mid_clear",           -- OURS: a default; an event may set its own
  surface = 4,                       -- OURS: CM's "Fast" track state (a rubbered-in race weekend)
  aiLevel = 95, aiAggression = 40,   -- OURS: used where an entry doesn't carry its own
}

R.season = {
  aiMastersPct = 20,                        -- OURS: share of AI drivers in the Masters Trophy (REGS 1.4.1: 45+)
  aiRookiePct = 20,                         -- OURS: share of AI rookies (REGS 1.4.1: fewer than 4 circuit races)
}

R.start = {                                 -- REGS 2.5 standing start (on AC's own grid start; no green-flag lap)
  oneMinuteS = 60, thirtySecS = 30, fiveSecBoardS = 5,
  redLightsAfterBoardS = 5,
  lightsOutMinS = 2, lightsOutMaxS = 7,     -- NCR Ch.12 App.6 Art.6.13: lights out 2-7 s after on
  jumpMoveM = 0.5,                          -- OURS: moved this far from the grid slot before lights out = jump start
  countdownFiveAtS = 10, countdownRedAtS = 5,  -- OURS: on AC's countdown, the 5 s board at 10 s, red lights at 5 s
  jumpRefS = 1,                             -- OURS: grid positions for the jump-start check, 1 s before lights out
  settleS = 2,                              -- OURS: the slot reference is taken this long after a car is put on its slot
  cooldownGapM = 25, cooldownEase = 0.85, cooldownMinKmh = 25,   -- OURS: closer than this to the car ahead, ease to this share of its speed
  cooldownFromKmh = 140, cooldownOverM = 600,   -- OURS: from about racing speed at the line down to that pace over this distance
  cooldownKmh = 100,                        -- OURS: AI pace on the cool-down lap (REGS 2.8: slow progressively)
}

-- Yellow flags (NCR Ch.12 App.8 Art.1.7 e/f, 1.8, 1.10) -------------------------------
R.yellow = {
  -- 1.8: waved yellow at the post before, double waved immediately before the incident,
  -- waved green immediately after. A car well off track: single yellow, then green.
  postBeforeDouble = 1,       -- sector before a double-yellow sector shows a single yellow
  sectorsDefault = 12,        -- OURS: even split when there's no marshal map for the track
  clearHoldS = 4,             -- OURS: flags stay out this long after the hazard clears
  lookAheadM = 120,           -- OURS: a car sees the next post's flag this far before the sector
  -- Hazard detection (OURS)
  stoppedKmh = 15,            -- slower than this ...
  stoppedForS = 1.5,          -- ... for this long = stopped car
  armedAboveKmh = 50,         -- a car only counts once it's done this speed (ignores grid / pit exit)
  gridStallS = 5,             -- OURS: at a race start, a car still under stoppedKmh this long after the
                              -- green is stalled on the grid and becomes a hazard (it never arms otherwise)
  offTrackWheels = 4,         -- all 4 wheels outside = car off track
  offTrackSlowKmh = 60,       -- off track and this slow = hazard (single yellow)
  clearAboveKmh = 40,         -- hazard clears once the car is back on track above this ...
  clearForS = 2,              -- ... for this long
  -- 1.10: overtaking under yellow is an offence until the green is passed.
  giveBackLaps = 1,           -- OURS: passer has this long to give the place back
  passPenalty = { kind = "time", seconds = 10 },  -- OURS, within Annexe A 1.3 (60 s cap); 3 pen. pts
  passWindowM = 60,           -- OURS: two cars closer than this are "racing" for the pass check
}
-- AI compliance (OURS, tuned in-game)
R.aiYellow = {
  singleFactor = 0.85,        -- single yellow: cap at 85% of the speed it entered the zone at
  singleMinKmh = 70,
  doubleFactor = 0.6,         -- double yellow: 60% of entry speed ...
  doubleMaxKmh = 100,         -- ... but never more than this
  doubleMinKmh = 40,
  nearIncidentM = 150,        -- within this of the hazard under double yellow ...
  nearIncidentKmh = 50,       -- ... crawl past
  caution = 4,                -- extra following distance (setAICaution, default 1)
  followGapM = 30,            -- don't close on the car ahead inside a yellow zone
  giveBackMinKmh = 50,        -- ... but never below this: above clearAboveKmh, or the car is itself a hazard under yellow
  giveBackAsideM = 60,        -- moves to one side with the other car this close behind ...
  giveBackOffset = 0.7,       -- ... by this much of the half-width (as cars waved past the Safety Car)
  giveBackFactor = 0.8,       -- passer slows to 80% of the passed car's speed until it's back behind
}
-- AI pitting (OURS). BRSCC MX-5 races are sprints with no scheduled stops; AC/mod AI pitting
-- (fuel estimate, other apps) emptied the field in the v0.1.0 test. In races, AI pit only for RC.
R.aiPitGuard = true
-- OURS: AC reports fuelPerLap as 0 until a car has done a lap, and in a timed race it starts the AI on ~1 L (seen
-- 2026-12-17 at Snetterton: the whole field ran dry into the pit lane on lap 2). Until AC's own figure arrives, the
-- top-up uses this deliberately generous estimate (an NA MX-5 racing uses roughly 0.12 L/km).
R.aiFallbackFuelLPerKm = 0.2
-- v0.1.1 overrode AC's race flag (Caution) for the player's HUD. 4 of 6 unexplained AI pit stops
-- started under that override, so it's off until proven player-only. Our HUD shows the flags.
R.useACFlagOverride = false

-- Track-limit detection (NCR Ch.12 App.7 Art.1.6b: any part of any tyre beyond the kerb edge).
-- v0.1.1: a wheel is "beyond" only if it's on a non-track surface that ISN'T a kerb (per-wheel
-- surface data). v0.1.0 used AC's wheelsOutside and flagged kerb-riding AI ~40 times in 80 s.
R.trackLimitWheels = 1        -- wheels beyond >= this = breach (NCR: any part of any tyre)
R.trackLimitMinS = 0.3        -- OURS: excursion must last this long (judge of fact can see it, App.7 1.10)
R.trackLimitRearmS = 1.0      -- all wheels back on for this long before the next breach can count
R.trackLimitMinKmh = 30
-- OURS: one incident = one breach. A spin or a slide can cross the line several times; a Judge of Fact (App.7 1.10)
-- reports it once. A new breach needs this long since the last one, as well as the re-arm above.
R.trackLimitIncidentS = 5.0
-- NCR App.7 1.6: a driver must not leave the track "without a justifiable reason". OURS, how we read that:
-- an excursion is justified (not counted) if the car was hit by another car within contactS before it, or a
-- stopped / spinning car (a hazard) was within hazardAheadM ahead. A spin of the driver's own still counts.
R.trackLimitJustified = { contactS = 2.0, hazardAheadM = 150 }

-- Red flag (REGS 2.6, NCR Ch.12 App.6 Art.9) ---------------------------------------------
R.redFlag = {
  caseALeaderLapsBelow = 2,                 -- REGS 2.6.2 "less than two race laps"
  caseCFraction = 0.75,                     -- REGS 2.6.4 "more than 75%"
  -- REGS 2.6.3 says "more than two laps" and 2.6.2 says "less than two": exactly 2 laps is not
  -- covered by either. OURS: exactly 2 laps = Case B.
  autoStoppedCars = 3,                      -- OURS: the circuit counts as blocked (REGS 2.6.1 "the need arise") with this many stopped ON track ...
  autoAfterS = 30,                          -- ... for this long. A single stopped car is the Safety Car (NCR App.8 Art.2), not a red
  slowKmh = 60,                             -- OURS: REGS 2.6.1 "slow to a safe and reasonable pace"
  gridZoneM = 300,                          -- OURS: slowed and this close to the line = back at the grid (it's put on its slot)
  gridWaitLaps = 1.2,                       -- OURS: ... or, on a longer circuit, this much of a lap at slowKmh
  gridWaitS = 150,                          -- OURS: at most this long for the field to reach the grid
  -- practice / qualifying (REGS 2.6.1: back to the pit lane; 2.3.1: no obligation to resume). All OURS:
  sessionAutoAfterS = 20,                   -- a car stopped ON track this long: red (there's no Safety Car in qualifying)
  sessionMinRedS = 60,                      -- the red lasts at least this long (the marshals' recovery)
  sessionClearS = 20,                       -- ... and the circuit clear this long, and every car in the pit lane
  sessionMaxRedS = 300,                     -- ... or this long whatever happens, then resume
  sessionMinLeftS = 120,                    -- less than this left: the session isn't resumed
  sessionHoldS = 60,                        -- AI held in their boxes in steps of this (AC forced-braking counter)
  caseBCarryS = 1800,                       -- OURS: a Case B relaunch's carried ledger is only picked up this soon after
}

return R
