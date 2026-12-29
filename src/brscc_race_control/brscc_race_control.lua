-- BRSCC Race Control: offline race control for the BRSCC Mazda MX-5 Championship (2026 regs + MSUK NCR).
-- Marshal posts (auto from geometry / recorded / even), yellow / double yellow, AI compliance,
-- overtaking under yellow with give-back, track limits ladder, drive-through / black flag, AI pit
-- guard, provisional report. Two windows: Settings and Race Control. Two HUD modes: practice / race.
-- Every rule lives in rules.lua with its reference. API usage is documented in API_NOTES.md.

local R = require("rules")
local S = require("sectors")
local F = require("flags")
local D = require("detect")
local YP = require("yellowpass")
local ST = require("stewards")
local AI = require("ai")
local HP = require("hud_panels")
local MT = require("meeting")
local RI = require("raceini")
local RN = require("racenum")
local SP = require("startproc")
local BF = require("blueflags")
local CDN = require("cooldown")
local RE = require("raceend")
local RO = require("raceout")
local RF = require("redflag")
local NT = require("neutral")
local SR = require("sessionred")
local SN = require("season")
local CC = require("cmchamp")
local CP = require("champpage")
local TZ = require("tlzones")
local BR = require("briefing")
local LP = require("lightpanels")
local SCC = require("sccar")
local CSND = require("carsound")
local WPK = require("windowpack")
local RSC = require("rc_safetycar")
local RRF = require("rc_redflag")
local HC = require("hud_common")
local A2 = require("hud_broadcast")
local SET = require("settings")
local AP = require("autoposts")
local GP = require("gaps")
local CX = require("compat")
local P = require("points")
local CT = require("contact")
local TS = require("testscn")
local CD = require("conduct")
local testScenarios   -- Settings > Testing; defined with the scenario helpers
local scnNote         -- likewise
local scnRelease      -- likewise
local clerkPanel      -- the Race Control window's Clerk calls
local clerkAct        -- voids the session (any Clerk call or test scenario)

local VERSION = "1.0.5"
SET.load()
local sim = ac.getSim()
local G = nil
-- What a race-control restart (red flag Case A) carries over into the new session: whether it was voided.
local restartCarry = nil

-- helpers ------------------------------------------------------------------------
local function fmtTime(ms)
  if not ms or ms < 0 then return "--:--" end
  local s = math.floor(ms / 1000)
  return string.format("%02d:%02d", math.floor(s / 60), s % 60)
end

local function fmtLap(ms)
  if not ms or ms <= 0 then return "-" end
  return string.format("%d:%06.3f", math.floor(ms / 60000), (ms % 60000) / 1000)
end

local function name(i) return ac.getDriverName(i) or ("Car " .. (i + 1)) end
-- The Safety Car is an extra entry the meeting adds (NCR App.8 Art.2): never a competitor.
local SC_NAME = "Safety Car"
local function isSC(i) return name(i) == SC_NAME end
local fieldOrig     -- the field's own AI levels while the test driver's field pace is applied

-- While race control holds cars still (red flag, its restart), AC must not "recover" them to their pit
-- boxes: it does that to any AI car stopped for ~20 s (seen in-game: red-flagged cars ended up retired
-- in the pits). physics.blockTeleportingToPits is newer than some CSP builds, so it's optional.
local pitBlock = nil
local function holdPitTeleports(on)
  if on and not physics.blockTeleportingToPits then ac.log("BRSCC RC: this CSP can't block pit teleports") end
  if on and not pitBlock and physics.blockTeleportingToPits then
    local ok, d = pcall(physics.blockTeleportingToPits)
    if ok then pitBlock = d end
    ac.log("BRSCC RC: pit teleports blocked: " .. tostring(ok))
  elseif not on and pitBlock then
    pcall(pitBlock); pitBlock = nil
  end
end

-- pad to n display characters (names like "Hołowczyc" are multi-byte UTF-8)
local function pad(str, n)
  local _, extra = str:gsub("[\128-\191]", "")
  return str .. string.rep(" ", math.max(0, n - (#str - extra)))
end

-- NCR App.7 1.6b via CSP per-wheel surface data: a wheel is beyond the track limit if it's on a
-- non-track surface that isn't a kerb and isn't pit lane. Returns count and a surface code string
-- ("T"/"x" = valid track or not, then the ac.SurfaceExtendedType number), or nil if unavailable.
local KERB = (ac.SurfaceExtendedType and ac.SurfaceExtendedType.Kerb) or 4
local function wheelsBeyond(car)
  local n, codes = 0, {}
  local ok = pcall(function()
    for w = 0, 3 do
      local wh = car.wheels[w]
      if not wh.surfacePitlane and not wh.surfaceValidTrack and wh.surfaceExtendedType ~= KERB then n = n + 1 end
      codes[w + 1] = (wh.surfaceValidTrack and "T" or "x") .. tostring(wh.surfaceExtendedType)
    end
  end)
  if not ok then return nil, "n/a" end
  return n, table.concat(codes, "/")
end

local function sessionKind()
  local t = sim.raceSessionType
  if t == ac.SessionType.Practice then return "practice" end
  if t == ac.SessionType.Qualify then return "qualifying" end
  if t == ac.SessionType.Race then return "race" end
  return nil
end

-- a soft two-tone chime with each race control message to you (Settings > Display), at most one per 1.5 s
local chimeEv, chimeAt = nil, -10
local function chime()
  if not SET.get("sounds") or not (ac.AudioEvent and ac.AudioEvent.fromFile) then return end
  local now = G and G.clock or 0
  if now - chimeAt < 1.5 and now >= chimeAt then return end
  chimeAt = now
  pcall(function()
    if chimeEv then chimeEv:dispose() end    -- a non-looping file event is spent once played
    chimeEv = ac.AudioEvent.fromFile({ filename = ac.getFolder(ac.FolderID.ScriptOrigin) .. "/sounds/chime.wav",
      use3D = false, loop = false }, false)
    chimeEv.volume = 0.5
    chimeEv:start()
  end)
end

local viewCache, viewAt, viewSession
local panelOpenT = 0      -- s left in which the Messages panel counts as on screen (set each time it's drawn)
-- into the log and the evidence files only: nothing a driver needs to read
local function note(text)
  G.log[#G.log + 1] = "[" .. fmtTime(sim.currentSessionTime) .. "] " .. text
  ac.log("BRSCC RC: " .. text)
end
local function say(text, toPlayer, illegal, signal)
  G.messages[#G.messages + 1] = { t = sim.currentSessionTime, text = text }
  if #G.messages > 60 then table.remove(G.messages, 1) end
  note(text)
  -- the log and the reports keep the rule references; on screen only decisions do
  local shown = (illegal and text or A2.driverText(text)):gsub("%s*%(severity %d+%)", "")   -- our own scale: for the report
  if toPlayer then
    -- AC's own bar covers our flags, so it's only used when our panel can't show it (Race mode, or a closed window)
    if SET.get("hudMode") == "race" or (panelOpenT <= 0 and G.clock > 1) then
      ac.setMessage("Race Control", shown, illegal and "illegal" or nil, 7)
    elseif panelOpenT <= 0 then G.barLater = { shown, illegal } end       -- too early to tell: the panels aren't drawn yet
    chime()
  end
  A2.postMessage(G, shown, toPlayer, illegal, signal)
  viewCache = nil   -- same-frame events can arrive while the session clock is paused
end

-- Marshal posts: a recorded map (map builder) wins; otherwise generated from the track geometry
-- (autoposts.lua: a post before each corner, gaps <= 350 m, names from sections.ini); "even" =
-- 12 evenly spaced (fallback / setting). Returns map, track id, description.
local function autoMap()
  if not (ac.hasTrackSpline and ac.hasTrackSpline()) then return nil end
  local ok, map = pcall(function()
    local sections = nil
    pcall(function() sections = AP.sectionsFromIni(ac.INIConfig.trackData("sections.ini")) end)
    local function pos(t) local v = ac.trackProgressToWorldCoordinate(t); return v.x, v.z end
    return (AP.build(pos, sim.trackLengthM, { sections = sections }))
  end)
  if ok and map and #map >= 3 then return map end
end

local function loadMap()
  local id = ac.getTrackFullID("_")
  local src = SET.get("postsSource")
  if src ~= "even" then
    local path = ac.getFolder(ac.FolderID.ScriptOrigin) .. "/data/tracks/" .. id .. ".json"
    if io.fileExists(path) then
      local ok, data = pcall(JSON.parse, io.load(path))
      if ok and type(data) == "table" and data.sectors then return S.normalise(data.sectors), id, "recorded map" end
    end
    local m = autoMap()
    if m then return m, id, "automatic from track geometry" end
  end
  return S.even(), id, "evenly spaced"
end

-- session lifecycle ---------------------------------------------------------------
-- Race numbers from each car's skin (racenum.lua); read once per session.
local function skinNumber(car, skin)
  return RN.fromSkin(skin, io.load(ac.getFolder(ac.FolderID.ContentCars) .. "/" .. car .. "/skins/" .. skin .. "/ui_skin.json"))
end
-- entries: the season's or meeting's entry list, when there is one
local function loadNumbers(entries)
  local found, names, roster = {}, {}, nil
  if entries then
    roster = {}
    for _, e in ipairs(entries) do
      local k, n = e.keys or {}, nil
      pcall(function()
        local model = k.MODEL and k.MODEL ~= "-" and k.MODEL or ac.getCarID(0)
        if k.SKIN and k.SKIN ~= "" then n = skinNumber(model, k.SKIN) end
      end)
      roster[#roster + 1] = { name = e.name, number = n }
    end
  end
  for i = 0, sim.carsCount - 1 do
    pcall(function()
      local car, skin = ac.getCarID(i), ac.getCarSkinID(i)
      if car and skin then found[i] = skinNumber(car, skin) end
    end)
    names[i] = name(i)
  end
  return RN.assign(found, sim.carsCount, names, roster)
end

local previewAt
local function init()
  previewAt = nil
  holdPitTeleports(false)
  if G then
    AI.releaseAll()
    -- The app owns its own HUD only.
  end
  local map, trackId, mapSource = loadMap()
  G = {
    kind = sessionKind(), map = map, trackId = trackId,
    flags = F.new(map), det = D.new(), yp = YP.new(),
    drivers = {}, prev = {}, black = {}, bwUntil = {}, tlLaps = {}, doubleLap = {}, exc = {},
    excursions = { "t_s,car,ai,spline,duration_s,max_wheels_outside,max_wheels_beyond,surfaces_fl_fr_rl_rr,counted" },
    laps = {}, finished = {}, contacts = {},
    messages = {}, log = {}, lastFlag = nil, reportWritten = false, mapSource = mapSource,
    gaps = GP.new(), lineT = nil, clock = 0, numbers = loadNumbers(),
    trace = { "t_s,car,ai,spline,lap,kmh,ai_cap_kmh,flag_level,hazard,wheels_out,in_pit,in_box,req_pit,fuel_l,fuel_per_lap,engine_life,gearbox_dmg" }, traceT = 0,
  }
  for i = 0, sim.carsCount - 1 do
    G.drivers[i] = ST.newDriver(i)
    G.laps[i], G.tlLaps[i] = {}, {}
  end
  -- switched off in Settings: the session runs as plain AC (no HUD, stewards, flags or AI overrides);
  -- read once per session, so a change takes effect at the next session start
  if not SET.get("raceControl") then G.off, G.kind = true, nil end
  G.tlz = TZ.new({})
  -- a timed race's length (BRSCC races are timed): the red-flag cases and the Case B restart need it
  pcall(function()
    local sec = RI.parse(io.load(ac.getFolder(ac.FolderID.ACDocuments) .. "/cfg/race.ini") or "").sections.SESSION_0
    G.raceMinutes = sec and tonumber(sec.LAPS) == 0 and tonumber(sec.DURATION_MINUTES) or nil
    -- our own chequered flag (raceend.lua): AC's race runs on past the real one, whose length is kept beside it
    local real = G.kind == "race" and G.raceMinutes and tonumber(sec.BRSCC_RACE_MINUTES)
    if real and real < G.raceMinutes then
      G.overMs, G.raceMinutes, G.re, G.flagged = (G.raceMinutes - real) * 60000, real, RE.new(), {}
    end
  end)
  if G.kind then
    if SET.get("testDriver") then say("TEST DRIVER ON - the AI drives your car (Settings > Testing to turn it off)", true, true) end
    note(("Briefing (%s): track limits per NCR App.7 1.11; marshal posts: %s"):format(G.kind, #map .. " " .. mapSource))
    -- not on the grid: AC draws its own start lights over it, and they can't be switched off (seen in-game 2026-12-29)
    if G.kind ~= "race" then
      say(("Race control is on. Pit lane %d km/h. Yellow flag: slow down, no overtaking until the green."):format(R.pitLimitKmh), true)
    end
  end
end

-- the session time left; in a race with our own chequered flag AC's clock runs R.overtimeMin past the real end
local function timeLeftMs() return math.max(0, (sim.sessionTimeLeft or 0) - (G.overMs or 0)) end

local function ctxFor(car)
  local sess = ac.getSession(sim.currentSessionIndex)
  local timed = sess and sess.isTimedRace
  return {
    session = G.kind, lap = car.lapCount, time = sim.currentSessionTime,
    leaderLap = sess and sess.leaderCompletedLaps or nil,
    lapsTotal = (sess and not timed) and sess.laps or nil,
    minutesLeft = (timed or G.kind ~= "race") and (timeLeftMs() / 60000) or nil,
  }
end

-- act on a stewards' decision ----------------------------------------------------------
local function apply(i, car, dec, label)
  if not dec then return end
  if G.reportWritten and not G.relaunching and (dec.kind == "time" or dec.kind == "dsq_session"
      or dec.kind == "grid" or (dec.penaltyPoints or 0) > 0) then
    G.amend = true
  end
  local me = not car.isAIControlled
  local who, k = name(i), dec.kind
  if k == "time" then
    say(("%s: +%ds time penalty - %s%s"):format(who, dec.seconds, label,
      dec.convertedFrom and " (drive-through converted, NCR App.10 2.1l)" or ""), me, true)
  elseif k == "drive_through" or k == "stop_go" then
    say(("%s: DRIVE-THROUGH - %s. Enter the pit lane within %d laps."):format(who, label, R.serveWithinLaps), me, true)
    if me then physics.setCarPenalty(ac.PenaltyType.MandatoryPits, R.serveWithinLaps) else AI.requestPit(i) end
  elseif k == "dsq_session" then
    say(("%s: BLACK FLAG - disqualified - %s"):format(who, label), me, true)
    G.black[i] = true
    G.drivers[i].pending = {}   -- a disqualified car has nothing left to serve
    if me then physics.setCarPenalty(ac.PenaltyType.BlackFlag, -1) end
  elseif k == "warning" then
    say(("%s: warning - %s"):format(who, label), me, false)
  elseif k == "reprimand" then
    say(("%s: reprimand - %s"):format(who, label), me, true)
  elseif k == "lap_deleted" then
    say(("%s: lap %d deleted - %s"):format(who, (dec.lap or 0) + 1, label), me, true)
  elseif k == "grid" then
    say(("%s: %d-place grid penalty - %s"):format(who, dec.places or 0, label), me, true)
  end
end

-- An offence with a set (OURS) penalty in R.offences, decided by the stewards; a reprimand outside races.
local function decide(i, key, label, ref)
  local car, d = ac.getCar(i), G.drivers[i]
  if not car or not d then return end
  local o = R.offences[key]
  local kind = G.kind == "race" and o.kind or "reprimand"
  apply(i, car, ST.penalise(d, kind, ctxFor(car), { seconds = o.seconds, reason = label, ref = ref }), label)
end

-- yellow-pass events ------------------------------------------------------------------
local function onPassEvent(ev, cars)
  local i = ev.passer
  local car = ac.getCar(i)
  if not car then return end
  local d, ctx = G.drivers[i], ctxFor(car)
  if ev.type == "code60" then
    apply(i, car, ST.penalise(d, "time", ctx, { seconds = R.code60OvertakeTimeS,
      reason = "overtaking under Code 60", ref = "NCR Ch.12 App.8 3.9" }), "overtaking under Code 60")
  elseif ev.type == "pass" then
    local post = G.map[S.at(G.map, car.splinePosition)].name
    if G.kind == "race" then
      say(("%s passed %s under yellow (%s) - give the place back"):format(name(i), name(ev.victim), post), not car.isAIControlled, true)
    elseif G.kind == "qualifying" then
      d.deletedLaps[car.lapCount] = true
      G.yp.open[i] = nil
      apply(i, car, { kind = "lap_deleted", lap = car.lapCount }, "overtaking under yellow (" .. post .. ")")
    else
      G.yp.open[i] = nil
      apply(i, car, ST.penalise(d, "reprimand", ctx, { reason = "overtaking under yellow" }), "overtaking under yellow (" .. post .. ")")
    end
  elseif ev.type == "given_back" then
    say(("%s gave the place back to %s - no further action"):format(name(i), name(ev.victim)), not car.isAIControlled)
  elseif ev.type == "expired" and G.kind == "race" then
    local pen = R.yellow.passPenalty
    apply(i, car, ST.penalise(d, pen.kind, ctx, { seconds = pen.seconds, reason = "overtaking under yellow",
      ref = "NCR Ch.12 App.8 1.10" }), "overtaking under yellow, place not given back")
  end
end

-- meeting -------------------------------------------------------------------------------------
-- A meeting (REGS 2.3.3: qualifying + races 1-3) lives in Documents/.../brscc-race-control/meetings/.
-- Between sessions the app writes race.ini and relaunches AC (verified in-game, docs/API_NOTES.md).
local function bestValid(i)
  local best
  if G.kind == "qualifying" and G.black[i] then return nil end
  for _, l in ipairs(G.laps[i] or {}) do if l.valid and l.ms and l.ms > 0 and (not G.countback or l.lap < G.countback[i].lap) and (not best or l.ms < best) then best = l.ms end end
  return best
end
-- live: the results window while cars are still racing
local function raceRows(live)
  local rows = {}
  local sess = G.kind == "race" and not G.countback and ac.getSession(sim.currentSessionIndex)
  local timed = sess and sess.isTimedRace and MT.timedResult(G.cross or {}, G.finished, G.finishLap or {}) or {}
  for i = 0, sim.carsCount - 1 do
    local car, d = ac.getCar(i), G.drivers[i]
    if car and d and not isSC(i) then
      local cb = G.countback and G.countback[i]
      local laps = (G.finishLap and G.finishLap[i]) or car.lapCount
      local finish = G.finished[i]
      if cb then laps, finish = cb.lap, cb.time end
      local tr = timed[i]
      if tr then
        laps = tr.lap
        finish = (not tr.pending or (live and not G.reportWritten and not car.isRetired)) and tr.time or nil
      end
      if G.out and G.out[i] and not cb then finish = nil end
      rows[#rows + 1] = { i = i, name = name(i), laps = math.max(0, laps - (G.lapOffset or 0)), finishMs = finish,
        penaltyS = d.timePenaltyS, dsq = d.dsq or G.black[i], bestMs = bestValid(i), retiredMs = G.retiredAt and G.retiredAt[i] }
    end
  end
  return rows
end
local function meetingDir()
  local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control"
  io.createDir(dir); io.createDir(dir .. "/meetings")
  return dir .. "/meetings"
end
local function raceIniPath() return ac.getFolder(ac.FolderID.ACDocuments) .. "/cfg/race.ini" end
-- The championship season (season.lua, REGS 1.5-1.7): one active season file
local function seasonFile()
  local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/seasons"
  io.createDir(dir)
  return dir .. "/active.json"
end
local function loadSeason(raw)
  local s
  pcall(function()
    local data = JSON.parse(raw or io.load(seasonFile()))
    if type(data) == "table" and data.entries and data.rounds then s = data end
  end)
  -- JSON can bring numbered tables back with text keys (a voided round leaves a gap): numbers again
  if s then
    for _, k in ipairs({ "rounds", "ppEvent" }) do
      if type(s[k]) == "table" then
        local t = {}
        for key, v in pairs(s[k]) do t[tonumber(key) or key] = v end
        s[k] = t
      end
    end
  end
  return s
end
-- Every save keeps the one before it in seasons/history (the newest R.seasonBackups kept): a season is a year of
-- racing, and one bad write must never lose it. "Restore the previous save" in the Championship window undoes one.
local function seasonHistoryDir()
  local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/seasons/history"
  io.createDir(dir)
  return dir
end
local function saveChecked(path, text)
  assert(io.save(path, text) ~= false and io.load(path) == text, "Could not verify " .. path)
end

-- again: the same event recorded again after a late penalty; the backup from before the event is already there
local function saveSeason(s, again)
  pcall(function()
    local old = not again and io.load(seasonFile())
    if old and #old > 0 then
      io.save(seasonHistoryDir() .. "/" .. os.date("%Y%m%d_%H%M%S") .. ".json", old)
      local list = io.scanDir(seasonHistoryDir(), "*.json") or {}
      table.sort(list)
      for k = 1, #list - 20 do io.deleteFile(seasonHistoryDir() .. "/" .. list[k]) end
    end
  end)
  saveChecked(seasonFile(), JSON.stringify(s))
end
-- Put the newest backup back as the season (and drop that backup). -> true if there was one
local function restoreSeason()
  local list = io.scanDir(seasonHistoryDir(), "*.json") or {}
  table.sort(list)
  local last = list[#list]
  if not last then return false end
  local path = seasonHistoryDir() .. "/" .. last
  local raw = io.load(path)
  local earlier = raw and loadSeason(raw)
  if not earlier or type(earlier.event) ~= "number" or type(earlier.entries) ~= "table"
      or type(earlier.rounds) ~= "table" or type(earlier.penaltyPoints) ~= "table"
      or not pcall(SN.standings, earlier) then return false end
  saveChecked(seasonFile(), raw)
  io.deleteFile(path)
  return true
end

-- Pit boxes at each installed calendar circuit (from its ui_track.json): the season grid's ceiling.
local function calendarPitboxes()
  local out, tracks = {}, ac.getFolder(ac.FolderID.ContentTracks)
  for i, ev in ipairs(R.calendar) do
    if ev.cm then
      local folder, layout = ev.cm:match("^(.*)%-([^%-]+)$")
      local path = layout and (tracks .. "/" .. folder .. "/ui/" .. layout .. "/ui_track.json") or (tracks .. "/" .. ev.cm .. "/ui/ui_track.json")
      pcall(function()
        local d = JSON.parse(io.load(path))
        out[i] = tonumber(d and d.pitboxes)
      end)
    end
  end
  return out
end
local function saveMeeting(m)
  local dir, text = meetingDir(), JSON.stringify(m)
  saveChecked(dir .. "/" .. m.id .. ".json", text)
  saveChecked(dir .. "/active.json", text)
end
-- The active meeting, if this session is the one it expects (same track, session named as it wrote).
local function attachMeeting(trackId)
  local m
  pcall(function()
    local data = JSON.parse(io.load(meetingDir() .. "/active.json"))
    if type(data) == "table" and data.entries then m = data end
  end)
  if not m or MT.finished(m) or m.track ~= trackId then return nil end
  MT.dropEntrant(m, SC_NAME)   -- meetings made before the fix carried the Safety Car as a competitor
  local here
  pcall(function() here = RI.parse(io.load(raceIniPath())).sections.SESSION_0.NAME end)
  if here ~= MT.current(m).name then return nil end
  return m
end
-- Relaunch AC into the next session. The whole race.ini is written first (RI.replaceRun): CSP's restart only
-- merges, and a session or car left from the launch before (a CM championship's race) would otherwise survive.
-- The relaunch marker: AC comes back on its setup screen, and race control presses Drive itself (ac.tryToStart),
-- as a driver goes from the paddock to the car between sessions. Only for our own relaunches, only fresh ones
-- (a crash or a quit leaves an old marker), and only while "Straight to the car" is on (Settings > Display).
local AUTOSTART_MAX_AGE_S, AUTOSTART_GIVE_UP_S = 300, 20
local function autoStartFile() return meetingDir() .. "/autostart.json" end

-- The Safety Car entered for a race (sccar.lua): the driver's choice, the XF if installed, else the BMW 1M.
local function scCarModel()
  local carsDir = ac.getFolder(ac.FolderID.ContentCars)
  local model, overridden = SCC.pick(SET.get("scCarModel"), function(m)
    local ok, yes = pcall(function() return io.dirExists(carsDir .. "/" .. m) end)
    return ok and yes
  end)
  if overridden then ac.log("BRSCC RC: chosen Safety Car not installed - using " .. model) end
  return model
end

-- a timed race gets a cool-down lap (REGS 2.8): AC's race runs on past ours, so it never takes the car away
local function withOvertime(spec)
  if spec and spec.type == 3 and (spec.minutes or 0) > 0 and SET.get("coolDownLap") then spec.overtime = R.overtimeMin end
  return spec
end

local function restartWith(text)
  pcall(function()
    local path = raceIniPath()
    io.save(path, RI.replaceRun(io.load(path) or "", text))
  end)
  pcall(function()
    local name = RI.parse(text).sections.SESSION_0.NAME
    io.save(autoStartFile(), JSON.stringify({ track = ac.getTrackFullID("_"), session = name, t = os.time() }))
  end)
  ac.restartAssettoCorsa(text)
end

local autoStart = { done = false }
local function autoStartCheck()
  if autoStart.done then return end
  local now = os.preciseClock and os.preciseClock() or os.time()
  if not autoStart.marker then
    local mk
    pcall(function() mk = JSON.parse(io.load(autoStartFile())) end)
    pcall(function() io.deleteFile(autoStartFile()) end)   -- one use, whatever happens next
    local here
    pcall(function() here = RI.parse(io.load(raceIniPath())).sections.SESSION_0.NAME end)
    if type(mk) ~= "table" or not SET.get("autoStart") or mk.track ~= ac.getTrackFullID("_") or mk.session ~= here
      or os.time() - (tonumber(mk.t) or 0) > AUTOSTART_MAX_AGE_S then autoStart.done = true; return end
    autoStart.marker, autoStart.since = mk, now
  end
  -- not isSessionStarted: practice and qualifying count as started while the driver is still in the pit menu
  if CX.get(sim, "isInMainMenu", nil) == false and autoStart.pressed then autoStart.done = true; return end
  if now - autoStart.since > AUTOSTART_GIVE_UP_S then autoStart.done = true; return end
  if (autoStart.next or 0) > now then return end
  autoStart.next = now + 0.5
  if CX.get(sim, "isInMainMenu", nil) == false then return end   -- still loading, or the menu isn't up yet
  local ok, started = pcall(function() return ac.tryToStart(false) end)
  if not autoStart.pressed then
    ac.log(("BRSCC RC: straight to the car: menu %s, tryToStart -> %s"):format(tostring(CX.get(sim, "isInMainMenu", nil)), tostring(ok and started)))
  end
  autoStart.pressed = true
  if ok and started then autoStart.done = true end
end

local function relaunch(m, grid)
  local spec = MT.spec(m)
  -- competitors only: the Safety Car is never an entrant (race.ini may still carry one from a race)
  local entries = {}
  for _, e in ipairs(m.entries) do if e.name ~= SC_NAME then entries[#entries + 1] = e end end
  if spec and spec.type == 3 and SET.get("neutralisation") ~= "code60" then
    entries[#entries + 1] = { name = SC_NAME, keys = { MODEL = scCarModel(), DRIVER_NAME = SC_NAME,
      SKIN = "", AI_LEVEL = 100, AI_AGGRESSION = 0, NATION_CODE = "GBR", NATIONALITY = "United Kingdom" } }
  end
  -- test meetings only (never counted): the test driver starts from a set grid slot instead of where it
  -- qualified, so the start and the Safety Car picking up the leader happen in front of the camera
  local slot = math.floor(SET.get("testDriverGrid") or 0)
  if m.test and SET.get("testDriver") and spec and spec.type == 3 and slot > 0 then
    local me
    for _, e in ipairs(entries) do if e.isPlayer then me = e.name end end
    local g = {}
    for _, nm in ipairs(grid or {}) do if nm ~= me then g[#g + 1] = nm end end
    if me then table.insert(g, math.min(slot, #g + 1), me) end
    grid = g
  end
  -- a championship round's conditions and the session's time of day (R.conditions, R.sessionTimes; OURS)
  local extra = {}
  local cond = m.seasonEvent and R.conditions[m.seasonEvent]
  local cur = MT.current(m)
  local hours = cur and R.sessionTimes[cur.key]
  if cond then
    extra[#extra + 1] = { "WEATHER", { { "NAME", cond.weather } } }
    extra[#extra + 1] = { "TEMPERATURE", { { "AMBIENT", cond.ambient }, { "ROAD", cond.ambient + 6 } } }
  end
  if hours then extra[#extra + 1] = { "LIGHTING", { { "SUN_ANGLE", ("%.2f"):format(R.sunAngle(hours)) }, { "TIME_MULT", 1 } } } end
  local text = RI.forSession(entries, grid, withOvertime(spec), extra)
  ac.log("BRSCC RC meeting: relaunching into " .. MT.current(m).name)
  restartWith(text)
end
-- The championship page (champpage.lua): rewritten whenever the season changes.
local function champPageFile() return ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/championship.html" end
local function writeChampPage(season)
  pcall(function()
    io.createDir(ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control")
    io.save(champPageFile(), CP.html(season, os.date("%d %b %Y %H:%M")))
  end)
end

-- Learnt racing-line spots per circuit (tlzones.lua): shipped ones in data/tracks/<id>_tl.json, plus the ones
-- learnt here in Documents/brscc-race-control/tracklimits/<id>.json.
local function tlZonesFile()
  local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/tracklimits"
  io.createDir(dir)
  return dir .. "/" .. G.trackId .. ".json"
end
local function saveTlZones()
  pcall(function() io.save(tlZonesFile(), JSON.stringify(G.tlz.zones)) end)
end
local function loadTlZones()
  local zones, seen = {}, {}
  for _, path in ipairs({ ac.getFolder(ac.FolderID.ScriptOrigin) .. "/data/tracks/" .. G.trackId .. "_tl.json", tlZonesFile() }) do
    pcall(function()
      local list = io.fileExists(path) and JSON.parse(io.load(path))
      for _, z in ipairs(type(list) == "table" and list or {}) do
        local from, to = tonumber(z.from), tonumber(z.to)
        local key = tostring(from) .. "-" .. tostring(to)
        if from and to and not seen[key] then seen[key] = true; zones[#zones + 1] = { from = from, to = to } end
      end
    end)
  end
  return zones
end
-- How the AI field uses the circuit (tlzones.lua, the default rule): learnt here, starting from the shipped one.
local function tlUseFile() return tlZonesFile():gsub("%.json$", "_use.json") end
local function saveTlUse() pcall(function() io.save(tlUseFile(), JSON.stringify(TZ.useSaved(G.tlu))) end) end
local function loadTracklimits(L)
  local saved
  for _, path in ipairs({ tlUseFile(), ac.getFolder(ac.FolderID.ScriptOrigin) .. "/data/tracks/" .. G.trackId .. "_use.json" }) do
    pcall(function() saved = saved or (io.fileExists(path) and JSON.parse(io.load(path))) or nil end)
  end
  G.tlz, G.tlu = TZ.new(loadTlZones()), TZ.use(L, saved)
  ac.log(("BRSCC RC: track limits: %s; this circuit's own line runs wide on %.1f%% of the lap"):format(
    SET.get("trackLimitMode"), TZ.lineShare(G.tlu)))
end

-- ── the season in Content Manager (cmchamp.lua): Drive > Championships ──────────────────────────────────────────
local function cmChampFile() return ac.getFolder(ac.FolderID.ACDocuments) .. "/champs/" .. CC.FILE_ID .. ".champ" end
-- the calendar circuits installed here, by CM's track id
local function cmInstalled()
  local tracksDir = ac.getFolder(ac.FolderID.ContentTracks)
  local installed = {}
  for _, ev in ipairs(R.calendar) do
    if ev.cm then
      local folder, layout = ev.cm:match("^(.*)%-([^%-]+)$")
      local ok = layout and io.dirExists(tracksDir .. "/" .. folder .. "/" .. layout) or io.dirExists(tracksDir .. "/" .. ev.cm)
      if ok then installed[ev.cm] = true end
    end
  end
  return installed
end
-- Bring CM's round counter in line with the season (it shows after CM is restarted).
local function syncCmProgress(season)
  pcall(function()
    local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/launcherdata/filestore"
    local path = dir .. "/champs.ini"
    local old = io.load(path)
    local new = CC.syncProgress(old, season, cmInstalled())
    if new ~= old then io.createDir(dir); io.save(path, new) end
  end)
end
-- Write (or rewrite) the season's CM championship: its fixed grid and a round per installed calendar circuit.
-- -> rounds written, events left out (circuit not installed). Nothing is written with no round (CM would choke).
local function writeCmChampionship(season)
  local installed = cmInstalled()
  local weathers = io.scanDir(ac.getFolder(ac.FolderID.Root) .. "/content/weather", "*") or {}
  local champ, missing = CC.build(season, installed, weathers)
  if #champ.rounds == 0 then return 0, missing end
  io.createDir(ac.getFolder(ac.FolderID.ACDocuments) .. "/champs")
  io.save(cmChampFile(), JSON.stringify(champ))
  syncCmProgress(season)
  return #champ.rounds, missing
end

-- Start the season's next event as a championship meeting (REGS 2.3.3: qualifying, then the races), straight into
-- qualifying. Session lengths from R.championship; drivers excluded from this event left out.
local function startChampEvent(season)
  local ev = SN.currentEvent(season)
  if not ev or (ev.track and ev.track ~= G.trackId) then
    say("Load the correct circuit for " .. (ev and ev.name or "this event") .. " before starting.", true, true)
    return
  end
  local excl = {}
  for _, n in ipairs(SN.excluded(season)) do excl[n] = true end
  local entries = {}
  for _, e in ipairs(season.entries) do if not excl[e.name] then entries[#entries + 1] = e end end
  local player = false
  for _, e in ipairs(entries) do if e.isPlayer then player = true end end
  if not player then say("You're excluded from this championship event. Sit it out from the Race Control window.", true, true); return end
  local nm = MT.new(os.date("%Y%m%d_%H%M%S") .. "_" .. G.trackId .. "_r" .. season.event, G.trackId, entries,
    { qualiMinutes = R.championship.qualiMinutes, raceMinutes = R.championship.raceMinutes, raceLaps = R.championship.raceLaps,
      races = ev.races })
  nm.seasonEvent, nm.eventName = season.event, ev.name
  saveMeeting(nm)
  G.meetingStarting = true
  relaunch(nm, nil)
end


-- The meeting this session belongs to (looked up once per session).
local function meetingNow()
  if not G.meetingChecked then G.meetingChecked = true; G.meeting = attachMeeting(G.trackId) end
  return G.meeting
end

-- A championship round launched from Content Manager: a race (CM's launch is only the ticket) at the season's next
-- circuit with exactly the season's drivers, and no meeting running. Race control takes it to qualifying before the
-- start. A one-off race there with other drivers (CM's random names) is left alone.
local function cmRoundCheck()
  if G.cmChecked or G.kind ~= "race" then return end
  G.cmChecked = true
  if meetingNow() then return end
  local season = loadSeason()
  if not season or SN.finished(season) then return end
  local present = {}
  for _, e in ipairs(RI.entries(RI.parse(io.load(raceIniPath()) or ""))) do present[e.name] = true end
  local excl = {}
  for _, n in ipairs(SN.excluded(season)) do excl[n] = true end
  for _, e in ipairs(season.entries) do
    if not excl[e.name] and not e.isPlayer and not present[e.name] then return end   -- not the season's grid
  end
  local ev = SN.currentEvent(season)
  if ev.track ~= G.trackId then
    for _, other in ipairs(R.calendar) do
      if other.track == G.trackId then
        say(("Championship: the next event is %s, not this circuit. Race control is off for the championship here.")
          :format(ev.name), true)
      end
    end
    return
  end
  say(("Championship round: %s. To qualifying (REGS 2.3.3)."):format(ev.name), true)
  startChampEvent(season)
end

-- A race launched in the BRSCC Race Weekend mode (CM Quick Drive; extension/lua/new-modes/brscc_weekend, which sets
-- '.brscc.mode'): a one-off meeting with this field, the race length chosen in CM, then qualifying first (OURS:
-- R.championship.qualiMinutes). Not when a meeting is already running or a championship round has just started.
local function modeWeekendCheck()
  if G.modeChecked or G.kind ~= "race" or G.meetingStarting then return end
  if ac.load(".brscc.mode") ~= "weekend" then return end   -- the mode script may load a frame later: asked again
  G.modeChecked = true
  if meetingNow() then return end
  local ini = RI.parse(io.load(raceIniPath()) or "")
  local entries = {}
  for _, e in ipairs(RI.entries(ini)) do if e.name ~= SC_NAME then entries[#entries + 1] = e end end
  local laps = tonumber(ini.sections.SESSION_0 and ini.sections.SESSION_0.LAPS) or tonumber(ini.sections.RACE and ini.sections.RACE.RACE_LAPS)
  local nm = MT.new(os.date("%Y%m%d_%H%M%S") .. "_" .. G.trackId, G.trackId, entries,
    { qualiMinutes = R.championship.qualiMinutes, raceMinutes = R.championship.raceMinutes,
      raceLaps = (laps and laps > 0) and laps or R.championship.raceLaps })
  say(("BRSCC Race Weekend: qualifying (%d min), then %d-minute races (BRSCC format; REGS 2.3.3).")
    :format(nm.opts.qualiMinutes, nm.opts.raceMinutes), true)
  saveMeeting(nm)
  G.meetingStarting = true
  relaunch(nm, nil)
end

-- Case B (REGS 2.6.3) as a fresh race: AC's AI can't be re-gridded in a running session (seen in-game: cars
-- teleported to the grid and the parked field never drove off). AC is relaunched with the restart grid (the
-- order one lap before the red) and the rest of the distance; the stewards' ledger and the void go with it,
-- matched by driver name. The restarted race is the result (REGS 2.6.3), so the meeting records it as usual.
local function caseBFile() return meetingDir() .. "/caseb.json" end
local function caseBRelaunch(red)
  if not ac.restartAssettoCorsa then return false end
  local ini = RI.parse(io.load(raceIniPath()))
  local sec = ini.sections.SESSION_0 or {}
  local m = meetingNow()
  local names, carry, out = {}, {}, {}
  for i = 0, sim.carsCount - 1 do
    names[i] = name(i)
    if G.out and G.out[i] then out[names[i]] = true end
    local d = G.drivers[i]
    if d and not isSC(i) then
      -- NCR App.6 9.1f: breaches on the laps the roll-back removes don't count (this car's laps after its
      -- classified crossing, at most one lap less than the leader's)
      local n, L = 0, math.max(red.leaderLaps - 1, 0)
      for lap in pairs((G.cross or {})[i] or {}) do if lap <= L and lap > n then n = lap end end
      local retained = n + (G.lapOffset or 0)
      d = JSON.parse(JSON.stringify(d))
      ST.rollBackTrackLimits(d, retained)
      ST.rebase(d, retained)
      carry[names[i]] = d
    end
  end
  local sess = ac.getSession(sim.currentSessionIndex)
  local scheduled = sess and (sess.laps or 0) - (G.lapOffset or 0) or 0
  local order = RF.order(G.cross or {}, red.leaderLaps, red.running)
  local plan = RF.caseBPlan(names, order, G.out, scheduled, red.leaderLaps)
  local entries = {}
  for _, e in ipairs(m and m.entries or RI.entries(ini)) do
    -- the player's car always goes in, at the back and still out of the race: without it AC put a stranger in the player's
    -- seat and the Safety Car fell off the end of the grid (seen in-game 2026-12-23)
    if e.name ~= SC_NAME and (e.isPlayer or not out[e.name]) then entries[#entries + 1] = e end
  end
  if G.scIndex and SET.get("neutralisation") ~= "code60" then
    entries[#entries + 1] = { name = SC_NAME, keys = { MODEL = scCarModel(), DRIVER_NAME = SC_NAME,
      SKIN = "", AI_LEVEL = 100, AI_AGGRESSION = 0, NATION_CODE = "GBR", NATIONALITY = "United Kingdom" } }
  end
  -- a timed race restarts for the time that was left when the red was first shown (OURS: REGS 2.6.3 gives no
  -- distance), at least a minute; a lap race for the rest of its laps
  local mins = G.raceMinutes and math.max(1, math.ceil((red.timeLeftS or 0) / 60)) or nil
  local spec = mins and { name = sec.NAME or "Race", type = 3, laps = 0, minutes = mins, raceLaps = 0 }
    or { name = sec.NAME or "Race", type = 3, laps = plan.laps, raceLaps = plan.laps }
  local text = RI.forSession(entries, plan.grid, withOvertime(spec))
  io.save(caseBFile(), JSON.stringify({ track = G.trackId, session = sec.NAME, t = os.time(), voided = G.voided,
    counted = plan.counted, drivers = carry, playerOut = out[names[0]] or nil }))
  say(("Case B: part 1 counted to lap %d; the race restarts over %s from that order (REGS 2.6.3) - " ..
    "restarting the session"):format(plan.counted, mins and (mins .. " min") or (plan.laps .. " laps")), true)
  restartWith(text)
  return true
end
-- The relaunched part 2 picks up what was carried (once, just after the relaunch, same track and session).
local function caseBPickUp()
  local data
  pcall(function() data = JSON.parse(io.load(caseBFile())) end)
  if type(data) ~= "table" or not data.drivers then return end
  io.save(caseBFile(), "")
  local here
  pcall(function() here = RI.parse(io.load(raceIniPath())).sections.SESSION_0.NAME end)
  if data.track ~= G.trackId or data.session ~= here or os.time() - (data.t or 0) > R.redFlag.caseBCarryS then return end
  for i = 0, sim.carsCount - 1 do
    local d = data.drivers[name(i)]
    if d and G.drivers[i] then
      for k, v in pairs(d) do if k ~= "id" then G.drivers[i][k] = v end end
      if d.dsq then G.black[i] = true end
    end
  end
  if data.voided then G.voided = data.voided end
  if data.playerOut then G.out = G.out or {}; G.out[0] = true end
  say(("Case B restart: part 2 of the race, after %d laps of part 1 - penalties carried (REGS 2.6.3)%s")
    :format(data.counted or 0, data.voided and "; still void (" .. data.voided .. ")" or ""), true)
end

-- The event's last race with our own flag: AC never ends it, so Content Manager would get no result ("Race cancelled").
-- It gets the official one, penalties included, in the file AC writes its own to (raceout.lua).
local function writeRaceOut()
  local cars, order, seen, byName, cross = {}, {}, {}, {}, {}
  for i = 0, sim.carsCount - 1 do
    cars[i + 1] = { name = name(i), car = ac.getCarID and ac.getCarID(i) or "", skin = ac.getCarSkinID and ac.getCarSkinID(i) or "" }
    byName[name(i)] = i
    cross[i] = G.cross and G.cross[i] or {}
  end
  for _, r in ipairs((MT.classifyRace(raceRows()))) do
    local i = byName[r.name]
    if i and not seen[i] then seen[i] = true; order[#order + 1] = i end
  end
  for i = 0, sim.carsCount - 1 do if not seen[i] then order[#order + 1] = i end end
  local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/out"
  io.createDir(dir)
  io.save(dir .. "/race_out.json", JSON.stringify(RO.build({ track = ac.getTrackFullID("-"), session = ac.getSessionName(sim.currentSessionIndex),
    minutes = G.raceMinutes, cars = cars, order = order, cross = cross })))
  note("Official result written for Content Manager (out/race_out.json)")
end

-- Record the finished session into the meeting (once).
local function recordMeeting()
  local m = meetingNow()
  if not m or (G.meetingRecorded and not G.amend) then return end
  -- Recompute from the same pre-session scores for retries and late cooldown penalties.
  G.meetingBefore = G.meetingBefore or JSON.stringify(m)
  m = assert(JSON.parse(G.meetingBefore))
  local ledger = {}
  for i, d in pairs(G.drivers) do ledger[name(i)] = { penaltyPoints = d.penaltyPoints, gridDrop = d.gridDrop,
    contactPenalties = d.contactPenalties or 0, contactDsq = d.contactDsq or false } end
  if G.kind == "qualifying" then
    local rows = {}
    for i = 0, sim.carsCount - 1 do
      if ac.getCar(i) then rows[#rows + 1] = { name = name(i), dsq = G.black[i], bestMs = bestValid(i), laps = #(G.laps[i] or {}) } end
    end
    MT.recordQualifying(m, rows)
  elseif G.kind == "race" then
    local out = MT.recordRace(m, raceRows(), G.voided ~= nil)
    -- REGS 4.2.2(iii): an offender who isn't classified can't serve a time penalty; it becomes a grid
    -- penalty in the next race
    local conduct = {}
    for i, d in pairs(G.drivers) do conduct[name(i)] = d.conductTimeS end
    for _, g in ipairs(MT.notClassifiedGridDrops(out, conduct)) do
      if ledger[g.name] then
        ledger[g.name].gridDrop = (ledger[g.name].gridDrop or 0) + g.places
        say(("%s: not classified - time penalty becomes a %d-place grid penalty next race (REGS 4.2.2)")
          :format(g.name, g.places), g.name == name(0), true)
      end
    end
  end
  if not G.voided then MT.carryLedger(m, ledger) end   -- a voided session's stewarding counts for nothing
  if not MT.nextSession(m) then                      -- last session: the meeting is complete
    MT.advance(m)
    -- the Organisers' review under the Driving Standards Policy (warnings are issued by the season)
    for _, r in ipairs(G.eventSaid and {} or MT.standardsReview(m)) do   -- once: a late penalty records the event again
      say(("Driving standards: %s - %s Warning due (%s)"):format(r.name, r.outcome == "red" and "Red" or "Yellow", r.reason), false, true)
    end
    -- a championship event: its races become the season's rounds (REGS 1.5-1.6)
    local s
    if m.seasonEvent then
      local current = io.load(seasonFile())
      if not G.seasonBefore then G.seasonBefore = current end
      assert(current == G.seasonBefore or current == G.seasonWritten, "Season changed during results update")
      s = loadSeason(G.seasonBefore)
      assert(s and s.event == m.seasonEvent, "Season event mismatch")
    end
    if s and s.event == m.seasonEvent and SN.addMeeting(s, m) then
      saveSeason(s, G.seasonWritten ~= nil)
      G.seasonWritten = io.load(seasonFile())
      syncCmProgress(s)
      writeChampPage(s)
      if not G.eventSaid then
        say(("Championship: %s added (rounds %d-%d)"):format(m.eventName or "event", SN.firstRound(m.seasonEvent),
          SN.firstRound(m.seasonEvent) + m.opts.races - 1), true)
      end
    end
    G.eventSaid = true
  end
  saveMeeting(m)
  G.meeting, G.meetingRecorded, G.resultsAt = m, true, nil
  if G.overMs and not MT.nextSession(m) then CX.guard("raceOut", writeRaceOut) end
end

-- Results window view: live order, then the provisional classification; qualifying by best valid lap.
local function shortName(n)
  local first, last = n:match("^(%S+)%s+(.+)$")
  return (first and (first:sub(1, 1) .. ". " .. last) or n):upper()
end
local function resultsView()
  if G.kind ~= "race" and G.kind ~= "qualifying" then return nil end
  local m = meetingNow()
  local cur = m and MT.current(m)
  local rs = { rows = {} }
  if G.kind == "race" then
    local rows = raceRows(true)
    local anyFinished = G.redDeclared or false
    for _, r in ipairs(rows) do if r.finishMs then anyFinished = true end end
    local sess = ac.getSession(sim.currentSessionIndex)
    rs.title = (cur and cur.name or "Race"):upper()
    rs.sub = (G.voided and "VOID (RACE CONTROL TEST)" or (anyFinished and "PROVISIONAL" or "LIVE")) .. ((sess and sess.laps or 0) > 0 and (" · " .. sess.laps .. " LAPS") or "")
    if not anyFinished then
      table.sort(rows, function(a, b) return ac.getCar(a.i).racePosition < ac.getCar(b.i).racePosition end)
      for k, r in ipairs(rows) do
        rs.rows[k] = { me = r.i == 0, pos = r.dsq and "DSQ" or tostring(k), no = G.numbers[r.i], name = r.name:upper(), laps = r.laps, time = "-",
          pen = (r.penaltyS or 0) > 0 and ("+" .. r.penaltyS .. " s") or "", pts = "-", dsq = r.dsq }
      end
    else
      local cls, fastest = MT.classifyRace(rows, not G.reportWritten)
      local lead = cls[1]
      local leadT = lead.finishMs and (lead.finishMs + (lead.penaltyS or 0) * 1000)
      for k, r in ipairs(cls) do
        local t = "-"
        if r.finishMs then
          local fin = r.finishMs + (r.penaltyS or 0) * 1000
          if k == 1 then t = fmtTime(fin)
          elseif r.laps < lead.laps then t = ("%d LAP%s"):format(lead.laps - r.laps, lead.laps - r.laps > 1 and "S" or "")
          elseif leadT then t = ("+%.3f"):format((fin - leadT) / 1000) end
        end
        rs.rows[k] = { me = r.i == 0, pos = r.dsq and "DSQ" or (r.classified and tostring(r.place) or ((r.finishMs or G.redDeclared) and "NC" or tostring(k))),
          no = G.numbers[r.i], name = r.name:upper(), laps = r.laps, time = t,
          pen = r.dsq and "BLACK" or ((r.penaltyS or 0) > 0 and ("+" .. r.penaltyS .. " s") or ""),
          pts = tostring(r.points), muted = r.finishMs ~= nil and not r.classified, dsq = r.dsq }
        if r.name == fastest and r.bestMs and r.bonus then
          rs.note = ("FASTEST VALID LAP · %s %s (+1)"):format(shortName(r.name), fmtLap(r.bestMs))
        end
      end
    end
  else
    local rows = {}
    for i = 0, sim.carsCount - 1 do
      if ac.getCar(i) and not isSC(i) then rows[#rows + 1] = { i = i, name = name(i), best = bestValid(i), laps = #(G.laps[i] or {}) } end
    end
    table.sort(rows, function(a, b)
      if (a.best ~= nil) ~= (b.best ~= nil) then return a.best ~= nil end
      if a.best and a.best ~= b.best then return a.best < b.best end
      return a.name < b.name
    end)
    rs.title = (cur and cur.name or "Qualifying"):upper()
    rs.sub = "BEST VALID LAP"
    for k, r in ipairs(rows) do
      rs.rows[k] = { me = r.i == 0, pos = G.black[r.i] and "DSQ" or tostring(k), dsq = G.black[r.i], no = G.numbers[r.i], name = r.name:upper(), laps = r.laps,
        time = r.best and (k == 1 and fmtLap(r.best) or ("+%.3f"):format((r.best - rows[1].best) / 1000)) or "-",
        pen = "", pts = "", muted = r.laps < R.minQualifyingLaps }
    end
    rs.note = ("FEWER THAN %d LAPS: BACK OF THE GRID (REGS 2.3.2)"):format(R.minQualifyingLaps)
  end
  if m then
    rs.standings = {}
    for _, st in ipairs(MT.standings(m)) do rs.standings[#rs.standings + 1] = { shortName(st.name), st.points } end
    rs.standingsNote = (G.meetingRecorded and "AFTER " or "BEFORE ") .. ((cur and cur.name) or "THE MEETING"):upper()
  end
  return rs
end

-- report ---------------------------------------------------------------------------------
local function writeReport(force)
  if (G.reportWritten and not force and not G.amend) or not G.kind then return end
  local out = {}
  local function w(s) out[#out + 1] = s end
  w(("BRSCC MAZDA MX-5 CHAMPIONSHIP - RACE CONTROL REPORT (PROVISIONAL)  v%s"):format(VERSION))
  w(("Track: %s   Session: %s   Written: %s"):format(G.trackId, G.kind, os.date("%Y-%m-%d %H:%M:%S")))
  w("Results are provisional (REGS 2.9). Penalties applied per rules.lua references.")
  w("")

  local rows = {}
  for i = 0, sim.carsCount - 1 do
    local car = ac.getCar(i)
    if car then
      local d = G.drivers[i]
      local best = bestValid(i)
      rows[#rows + 1] = { i = i, car = car, d = d, best = best,
        fin = G.finished[i] and (G.finished[i] + d.timePenaltyS * 1000) or nil }
    end
  end

  if G.kind == "race" then
    -- classification per NCR Ch.12 App.9 Art.1.11 (meeting.lua): 80% of the winner's laps, across the
    -- line within 4 minutes of the winner; time penalties added to the finish time
    local cls, fastestName = MT.classifyRace(raceRows())
    w("POS  NO   DRIVER                      LAPS  FINISH(+PEN)   PEN   TL  PP  POINTS")
    for pos, r in ipairs(cls) do
      local d = G.drivers[r.i]
      local fin = r.finishMs and fmtTime(r.finishMs + (r.penaltyS or 0) * 1000) or "-"
      w(("%-4s %s %4d  %-12s %4ds %3d %3d  %d"):format(r.dsq and "DSQ" or (r.classified and tostring(r.place) or "NC"),
        pad("#" .. (G.numbers[r.i] or "?"), 4) .. " " .. pad(r.name, 27), r.laps, r.classified and fin or ("NC " .. fin), r.penaltyS or 0, d.trackLimits, d.penaltyPoints, r.points))
    end
    local fl
    for _, r in ipairs(cls) do if r.name == fastestName and r.bonus then fl = { id = r.i, ms = r.bestMs } end end
    if fl then w(("Fastest valid lap: %s %s (+1 point)"):format(name(fl.id), fmtLap(fl.ms))) end
  else
    table.sort(rows, function(a, b)
      if (a.best ~= nil) ~= (b.best ~= nil) then return a.best ~= nil end
      return (a.best or 0) < (b.best or 0)
    end)
    w("POS  DRIVER                      BEST VALID   LAPS  DELETED  NOTE")
    for pos, r in ipairs(rows) do
      local del = 0
      for _ in pairs(r.d.deletedLaps) do del = del + 1 end
      local note = ""
      if G.kind == "qualifying" and #G.laps[r.i] < R.minQualifyingLaps then
        note = "fewer than 3 laps (REGS 2.3.2): start from the back"
      end
      if r.d.dsq then note = "DSQ" end
      w(("%-4d %s %-12s %4d  %7d  %s"):format(pos, pad(name(r.i), 27), fmtLap(r.best), #G.laps[r.i], del, note))
    end
  end

  w("")
  w("COMPATIBILITY")
  w("  CSP: " .. CX.cspVersion())
  local miss = CX.missingList()
  w("  Fields not in this CSP version: " .. (#miss > 0 and table.concat(miss, ", ") or "none"))
  if #CX.errorOrder == 0 then w("  Script errors: none") end
  for _, k in ipairs(CX.errorOrder) do w(("  ERROR x%d  %s"):format(CX.errors[k], k)) end
  w("")
  w("RACE CONTROL LOG")
  for _, l in ipairs(G.log) do w("  " .. l) end
  w("")
  w("CONTACTS (evidence, REGS 2.13 equivalent)")
  for _, c in ipairs(G.contacts) do w("  " .. c) end

  local dir = ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control"
  io.createDir(dir)
  io.createDir(dir .. "/reports")
  local base = dir .. "/reports/" .. os.date("%Y-%m-%d_%H%M%S") .. "_" .. G.trackId .. "_" .. G.kind
  if force then base = base .. "_snapshot"
  else G.reportBase = G.reportBase or base; base = G.reportBase end
  io.save(base .. ".txt", table.concat(out, "\r\n"))
  io.save(base .. "_trace.csv", table.concat(G.trace, "\r\n"))
  io.save(base .. "_excursions.csv", table.concat(G.excursions, "\r\n"))
  local ledger = {}
  for i, d in pairs(G.drivers) do
    ledger[#ledger + 1] = { car = i, driver = name(i), penaltyPoints = d.penaltyPoints, timePenaltyS = d.timePenaltyS,
      trackLimits = d.trackLimits, dsq = d.dsq, gridDrop = d.gridDrop, log = d.log }
  end
  io.save(base .. ".json", JSON.stringify({ version = VERSION, track = G.trackId, session = G.kind, drivers = ledger }))
  note("Provisional report written: Documents/Assetto Corsa/brscc-race-control/reports")
  if not G.resultsSaid then G.resultsSaid = true; say("Provisional results are out", true) end   -- once, not at every late penalty
  if not force then
    recordMeeting()
    if G.tlu then saveTlUse() end
    G.reportWritten, G.amend = true, nil
  end
end

-- A race is over for race control once every running car has taken the flag, or 4 minutes after the
-- winner (NCR Ch.12 App.9 Art.1.11: later than that, a car can't be classified anyway).
local function raceOver()
  local first
  for _, t in pairs(G.finished) do if not first or t < first then first = t end end
  if not first then return false end
  if sim.currentSessionTime - first > R.classification.afterWinnerS * 1000 then return true end
  for i = 0, sim.carsCount - 1 do
    local c = ac.getCar(i)
    if c and not isSC(i) and not G.finished[i] and not c.isRetired and not c.isInPitlane and not G.black[i]
        and not (G.out and G.out[i]) then return false end
  end
  return true
end

-- Qualifying is over once the clock has run out and every car has crossed the line again or is in the
-- pit lane (R.qualiOverAfterS at most).
local function qualiOver()
  if (sim.sessionTimeLeft or 1) > 0 then return false end
  if not G.qualiEndT then
    G.qualiEndT, G.qualiEndLaps = sim.currentSessionTime, {}
    for i = 0, sim.carsCount - 1 do local c = ac.getCar(i); if c then G.qualiEndLaps[i] = c.lapCount end end
    return false
  end
  if sim.currentSessionTime - G.qualiEndT > R.qualiOverAfterS * 1000 then return true end
  for i = 0, sim.carsCount - 1 do
    local c = ac.getCar(i)
    if c and not isSC(i) and not c.isInPitlane and not c.isRetired and c.lapCount <= (G.qualiEndLaps[i] or 0) then return false end
  end
  return true
end

-- main tick -----------------------------------------------------------------------------
local update
-- the state and helpers the rc_* modules use (G is replaced at every session start, so read it each frame)
local function rcEnv()
  return { G = G, say = say, name = name, isSC = isSC, writeReport = writeReport, caseBRelaunch = caseBRelaunch,
    meetingDir = meetingDir, scnNote = scnNote, scnRelease = scnRelease, setCarry = function(v) restartCarry = v end }
end
-- Test driver: the game's AI drives the player car (physics.setCarAutopilot, user car only; it
-- invalidates laps). Remembered in settings; race control warns at every session start while it's on.
-- The player car is still judged like every other car.
local testDriver, testDriverApplied = SET.get("testDriver") or false, false
local applyLayout   -- defined with the HUD windows below
local layoutTried = false
-- AC's "Session Over" text sits over our FINISHED banner. Hidden while race control runs the session; AC still goes on
-- to its results (seen in-game 2026-12-23).
local sessionOverBlock
local function hideSessionOver(on)
  if on == (sessionOverBlock ~= nil) or not ac.blockSystemMessages then return end
  CX.guard("sessionOver", function()
    if on then sessionOverBlock = ac.blockSystemMessages("[Ss]ession [Oo]ver|SESSION OVER") or false
    else
      if sessionOverBlock then sessionOverBlock() end
      sessionOverBlock = nil
    end
  end)
end
function script.rcUpdate(dt)
  CX.guard("carSound", CSND.update, sim, dt, not sim.isPaused)     -- the Jaguar's engine, in replays too
  if sim.isOnlineRace or sim.isReplayActive then return end
  if G then hideSessionOver(not G.off) end
  panelOpenT = panelOpenT - dt
  -- a session's first messages: by now our panel has been drawn, or it's closed and AC's bar has to do (it used to cover the
  -- start lights at every start, seen in-game 2026-12-29)
  if G and G.barLater and G.clock > 1 then
    if panelOpenT <= 0 then ac.setMessage("Race Control", G.barLater[1], G.barLater[2] and "illegal" or nil, 7) end
    G.barLater = nil
  end
  -- first launch: place the panels once, a couple of seconds in (the app windows exist by then); one try
  -- per session, so a CSP that lists the windows differently costs nothing
  if not SET.get("layoutApplied") and not layoutTried and G and G.clock > 2 then
    layoutTried = true
    CX.guard("layout", function() if applyLayout() > 0 then SET.set("layoutApplied", true) end end)
  end
  if G and G.off then
    -- race control off: nothing of ours may keep driving or slowing anyone
    if testDriverApplied then CX.guard("testDriver", physics.setCarAutopilot, false, false); testDriverApplied = false end
    if fieldOrig then
      CX.guard("fieldPace", function() for i, lvl in pairs(fieldOrig) do physics.setAILevel(i, lvl) end end)
      fieldOrig = nil
    end
    return
  end
  if testDriver ~= testDriverApplied then
    if CX.guard("testDriver", physics.setCarAutopilot, testDriver, false) then testDriverApplied = testDriver end
  end
  -- the test driver's pace (AI level, 1 = AC's 100%); AC can reset it at a session start, so it's kept applied
  if testDriver and physics.setAILevel then
    local want = math.min(SET.get("testDriverPace") or 1, 1)   -- over 1 the AI stalled on track in-game
    local car0 = ac.getCar(0)
    if car0 and math.abs(CX.get(car0, "aiLevel", -1) - want) > 0.005 then CX.guard("testDriverPace", physics.setAILevel, 0, want) end
  end
  -- testing aid: the rest of the field slowed (AI level) while the test driver is on, so the test driver runs at
  -- the front where the start and the Safety Car happen; each car's own level comes back when it's turned off
  if physics.setAILevel then
    CX.guard("fieldPace", function()
      local sim = ac.getSim()
      local want = testDriver and SET.get("testFieldPace") or nil
      fieldOrig = fieldOrig or {}
      for i = 1, sim.carsCount - 1 do
        local c = ac.getCar(i)
        local lvl = c and CX.get(c, "aiLevel", -1) or -1
        if c and lvl >= 0 and not isSC(i) then
          if want then
            if not fieldOrig[i] then fieldOrig[i] = lvl end
            local target = math.min(want, fieldOrig[i])
            if math.abs(lvl - target) > 0.005 then physics.setAILevel(i, target) end
          elseif fieldOrig[i] then
            physics.setAILevel(i, fieldOrig[i]); fieldOrig[i] = nil
          end
        end
      end
    end)
  end
  CX.guard("update", update, dt)
  CX.guard("autoContinue", function()
    local m = G and G.meetingRecorded and not G.amend and not G.stayHere and not G.relaunching
      and not (G.incidents and #G.incidents > 0) and G.meeting
    if not m or not MT.nextSession(m) then return end
    if G.overMs and G.finishedAt and not G.homeAt then return end      -- still on the cool-down lap
    G.autoAt = G.autoAt or (os.time() + R.meetingAutoContinueS)
    if os.time() >= G.autoAt and not G.relaunching then
      local nextMeeting = JSON.parse(JSON.stringify(m))
      local grid = MT.advance(nextMeeting)
      saveMeeting(nextMeeting)
      G.relaunching = true
      relaunch(nextMeeting, grid)
    end
  end)
end
update = function(dt)
  if not (sim.isOnlineRace or sim.isReplayActive) and not autoStart.done then CX.guard("autoStart", autoStartCheck) end
  if sim.isOnlineRace or sim.isPaused or sim.isReplayActive then return end
  if G then G.clock = G.clock + dt end
  if not G then init() end
  if not G.kind then return end
  if G.kind == "race" and not G.caseBChecked then G.caseBChecked = true; CX.guard("caseBPickUp", caseBPickUp) end
  if not G.numbersChecked then
    G.numbersChecked = true
    CX.guard("numbers", function()
      local m = meetingNow()
      local season = m and m.seasonEvent and loadSeason()
      if m then G.numbers = loadNumbers(season and season.entries or m.entries) end
    end)
  end
  local L = sim.trackLengthM
  local running = sim.isSessionStarted and sim.currentSessionTime > 0
  if G.kind == "race" and not running and not G.cmChecked then CX.guard("cmRound", cmRoundCheck) end
  if G.kind == "race" and not running and not G.modeChecked then CX.guard("modeWeekend", modeWeekendCheck) end
  if G.kind == "race" and not running and not G.slots then
    pcall(function()
      local slots = {}
      for _, c in ac.iterateCars() do
        slots[c.racePosition] = { pos = vec3(c.position.x, c.position.y, c.position.z), look = vec3(c.look.x, c.look.y, c.look.z) }
      end
      G.slots = slots
    end)
  end

  -- 1. snapshot
  local snap = {}
  for _, car in ac.iterateCars() do
    local i = car.index
    if isSC(i) then G.scIndex = i; goto nextCar end
    -- before the start AC holds currentSessionTime at -DBL_MAX: timing it poisons every gap
    if running then GP.update(G.gaps, i, car.lapCount, car.splinePosition, sim.currentSessionTime / 1000) end
    if i == 0 and G.prev[0] and car.lapCount > G.prev[0].lap then G.lineT = G.clock end
    local beyond, codes = wheelsBeyond(car)
    snap[i] = { spline = car.splinePosition, speed = car.speedKmh, wheelsOut = car.wheelsOutside,
      -- a car held on its grid slot (standing start, or parked on the grid under a red) is not an incident
      inPit = car.isInPitlane or ((G.held and G.held[i] and not G.startDone) or (G.red and G.red.held[i])) or false,
      retired = car.isRetired, lap = car.lapCount, beyond = beyond, codes = codes,
      -- past the chequered flag (OURS): AC's AI pulls over and parks on the cool-down lap, which is no incident
      -- qualifying likewise: once a car has crossed the line after the clock ran out, or the session is recorded (seen
      -- in-game 2026-12-22: a car parked after the flag brought out a red, which would void the laps still being driven)
      finished = (G.kind == "race" and (G.finished[i] ~= nil or CX.get(car, "isRaceFinished", false)))
        or (G.kind == "qualifying" and (G.reportWritten or (G.qualiEndLaps and G.qualiEndLaps[i]
          and car.lapCount > G.qualiEndLaps[i]))) or false }
    -- when a car retired (or the marshals took it), for the order of retirement in the results
    if running and G.kind == "race" then
      G.retiredAt = G.retiredAt or {}
      if car.isRetired or (G.out and G.out[i]) then G.retiredAt[i] = G.retiredAt[i] or sim.currentSessionTime
      else G.retiredAt[i] = nil end
    end
    -- excursion log (every time any wheel leaves AC's allowed area): for tuning track limits
    local out = (beyond or 0) > 0 or car.wheelsOutside > 0
    local e = G.exc[i]
    if out and not car.isInPitlane and car.speedKmh > 30 then
      if not e then e = { t0 = sim.currentSessionTime, spline = car.splinePosition, wo = 0, by = 0 }; G.exc[i] = e end
      e.wo = math.max(e.wo, car.wheelsOutside)
      if (beyond or 0) >= e.by then e.by, e.codes = beyond or 0, codes end
    elseif e then
      if #G.excursions < 20000 then
        G.excursions[#G.excursions + 1] = ("%.1f,%d,%d,%.4f,%.2f,%d,%d,%s,%d"):format(e.t0 / 1000, i,
          car.isAIControlled and 1 or 0, e.spline, (sim.currentSessionTime - e.t0) / 1000, e.wo, e.by,
          e.codes or "", e.counted and 1 or 0)
      end
      G.exc[i] = nil
    end
    ::nextCar::
  end

  -- off the track, for judging driving: all four wheels past the kerbs, and not at a spot that is really this
  -- where cars often run wide by themselves (tlzones.lua). Judged on AC's own area instead, cars using the exit at Donington counted as
  -- "forced off" by whoever was beside them (seen in-game 2026-12-22: every such penalty there was at a learnt spot)
  if not G.tlu then loadTracklimits(L) end
  if G.clock - (G.tluSaved or G.clock) >= 60 then saveTlUse(); G.tluSaved = G.clock end
  G.tluSaved = G.tluSaved or G.clock
  for _, sn in pairs(snap) do
    sn.off = (sn.beyond or sn.wheelsOut) >= R.yellow.offTrackWheels and not TZ.common(G.tlu, sn.spline * L)
      and not (SET.get("trackLimitMode") == "lenient" and TZ.exempt(G.tlz, sn.spline * L))
  end

  -- 1a. red flag in a race (rc_redflag.lua)
  RRF.race(rcEnv(), dt, snap, L, running)

  -- 1e. Safety Car (rc_safetycar.lua)
  local neut = SET.get("neutralisation")
  RSC.update(rcEnv(), dt, snap, L, running)

  -- 1e2. Code 60 (NCR App.8 Art.3) or Full Course Yellow (Art.4), when the event's Final Instructions name
  -- one instead of the Safety Car: a car stopped on track for R.sc.deployAfterS calls it (or the Clerk);
  -- the whole field to 60 / 80 km/h, no overtaking; ended with a prepare-to-go-green countdown. An FCY
  -- whose stopped car is still there after R.fcy.escalateAfterS becomes a Safety Car (4.12).
  G.neutralKmh, G.neutralActive = nil, nil
  G.scRestricted = G.scState and NT.scActive(G.scState) and not G.red
  if G.scRestricted or G.red then G.nst, G.nStopT, G.escalateSC, G.clerkNeutral = nil, 0, nil, nil end
  if G.kind == "race" and running and (neut == "code60" or neut == "fcy") and not G.scRestricted
      and (G.startDone or not SET.get("standingStart")) and not G.red then
    CX.guard("neutral", function()
      local c60 = neut == "code60"
      if G.nst and G.nst.kind ~= neut then G.nst = nil end    -- switched in Settings mid-race: start afresh
      if not G.nst then G.nst = c60 and NT.newC60() or NT.newFCY(); G.nst.kind = neut end
      local stopped, any = false, false
      for _, h in ipairs(G.hazards or {}) do any = true; if h.severity == 2 then stopped = true end end
      G.nStopT = (stopped and G.nst.phase == "none") and (G.nStopT or 0) + dt or 0
      local leadLap = 0
      for _, sn in pairs(snap) do leadLap = math.max(leadLap, sn.lap) end
      local call = (G.nStopT >= R.sc.deployAfterS or G.clerkNeutral) and next(G.finished) == nil
      G.clerkNeutral = nil
      if call and G.nst.phase == "none" then
        G.nStopT = 0
        if c60 then NT.callC60(G.nst, leadLap); say("CODE 60 in 15 s - 60 km/h, no overtaking (NCR App.8 Art.3)", true)
        else NT.callFCY(G.nst); say("FULL COURSE YELLOW - 80 km/h, no overtaking, single file (NCR App.8 Art.4)", true) end
      end
      -- (not "c60 and A or B": updateC60 returns nil most frames, which ran the FCY update on Code 60's state
      -- and errored every frame in-game, so the Code 60 cap never reached the AI)
      local ev
      if c60 then ev = NT.updateC60(G.nst, dt, { hazards = any, leaderLap = leadLap })
      else ev = NT.updateFCY(G.nst, dt, { hazards = any, stoppedOnTrack = stopped }) end
      if ev == "remain" then say("Green postponed. Remain under " .. (c60 and "Code 60" or "Full Course Yellow"), true)
      elseif ev == "active" then say("CODE 60 - 60 km/h, no overtaking (NCR App.8 3.5)", true)
      elseif ev == "prepare_green" then say("Prepare to go green - racing resumes in less than 30 s (NCR App.8 3.7)", true)
      elseif ev == "green" then say("Green flag - racing resumes (NCR App.8 3.8)", true)
      elseif ev == "escalate_sc" then
        say("Safety Car requested. Full Course Yellow remains in force until deployment.", true)
        G.escalateSC = true
      end
      local on = G.nst.phase == "active" or G.nst.phase == "ending"
      -- the AI starts slowing on the 5-4-3-2-1 boards (3.2), as a driver would: AC's AI brakes gently to a new
      -- top speed and, capped only at the board, the whole field was still over 65 km/h 8 s later (in-game)
      local boards = c60 and G.nst.phase == "countdown" and G.nst.t >= R.code60.countdownS - R.code60.aiSlowBeforeS
      if boards then G.neutralKmh = R.code60Kmh end
      if not stopped or c60 then G.escalateSC = nil end
      if on then
        G.neutralActive = neut
        G.neutralKmh = c60 and R.code60Kmh or R.fcyKmh
        for i, sn in pairs(snap) do
          if not sn.inPit and not G.finished[i] then
            local fast = c60 and NT.c60Speeding(G.nst, i, sn.speed, dt) or (not c60 and NT.fcySpeeding(G.nst, i, sn.speed, dt))
            if fast then decide(i, "neutralSpeeding", ("over %d km/h under %s"):format(G.neutralKmh, c60 and "Code 60" or "the FCY"),
              c60 and "NCR Ch.12 App.8 3.5" or "NCR Ch.12 App.8 4.5") end
          end
        end
      end
      G.neutralView = G.nst.phase ~= "none" and { kind = neut, phase = G.nst.phase,
        board = c60 and NT.c60Board(G.nst, leadLap) or nil } or nil
    end)
  else
    G.neutralView = nil
  end

  -- 1b. the standing start (REGS 2.5, NCR App.6) on AC's own grid start. AC holds the grid and runs the
  -- lights; the boards follow its countdown. The green-flag lap (REGS 2.5.2) is left out: AC's AI can't be
  -- re-gridded after one (tried in-game three ways: cars stop behind the parked grid short of the line,
  -- or freeze in AC's pre-start state). A jump start is a car that moved off its slot before lights out.
  if G.kind == "race" and SET.get("standingStart") and not G.startDone and not G.start then
    CX.guard("start", function()
      local left = CX.get(sim, "timeToSessionStart", -1)
      if not running then
        if left and left > 0 then
          G.startView = SP.countdown(left / 1000)
          if left / 1000 <= R.start.jumpRefS and not G.gridRef then
            G.gridRef = {}
            for i = 0, sim.carsCount - 1 do
              local c = ac.getCar(i)
              if c and not isSC(i) then G.gridRef[i] = { x = c.position.x, z = c.position.z } end
            end
          end
          for i, ref in pairs(G.gridRef or {}) do   -- off the slot before lights out = jump start
            local c = ac.getCar(i)
            if c and not ref.jumped and G.drivers[i] then
              local dx, dz = c.position.x - ref.x, c.position.z - ref.z
              if math.sqrt(dx * dx + dz * dz) > R.start.jumpMoveM then
                ref.jumped = true
                apply(i, c, ST.jumpStart(G.drivers[i], ctxFor(c)), "false start (NCR App.6 Art.7)")
              end
            end
          end
        end
        return
      end
      G.startDone, G.startView, G.gridRef = true, nil, nil
      G.lightsOutAt = G.clock
      AI.freshStart(sim.carsCount, G.scIndex)
      say("Lights out - race start", true)
    end)
  end

  -- 1b2. a red-flag restart (1a) from the grid: 5 s board, red lights, lights out (startproc phases)
  if G.kind == "race" and running and G.start and not G.startDone then
    CX.guard("restart", function()
      for i, h in pairs(G.held) do
        local car = ac.getCar(i)
        h.t = (h.t or 0) + dt
        -- the jump-start reference, settleS after the car was put on its slot (a re-grid moves it a little)
        if car and not h.pos and h.t >= R.start.settleS then
          h.pos = { x = car.position.x, z = car.position.z }
        end
        if car and h.pos and not h.jumped then
          local dx, dz = car.position.x - h.pos.x, car.position.z - h.pos.z
          if SP.isJump(G.start, math.sqrt(dx * dx + dz * dz)) then
            h.jumped = true
            apply(i, car, ST.jumpStart(G.drivers[i], ctxFor(car)), "false start (NCR App.6 Art.7)")
          end
        end
      end
      G.startView = SP.update(G.start, dt, { gridComplete = true })
      if G.startView.started then
        G.startDone, G.lightsOutAt = true, G.clock
        for i in pairs(G.held) do physics.setGentleStop(i, false) end
        D.raceStarted(G.det, snap)               -- every car gets its grid-stall clock again
        say("Lights out - race start", true)
      end
    end)
  end

  -- 1b3. our own chequered flag (raceend.lua): the leader at the line once the time is up, then everyone at theirs
  if G.overMs and running and not G.red then
    local cars = {}
    for i, sn in pairs(snap) do
      if not isSC(i) then cars[i] = { lap = sn.lap, running = not sn.retired and not (G.out and G.out[i]) and not G.black[i] } end
    end
    for i in pairs(RE.update(G.re, cars, (sim.sessionTimeLeft or 0) - G.overMs)) do G.flagged[i] = true end
    if G.finishedAt and not G.homeAt then
      local me = snap[0]
      G.coolStopT = me.speed < 3 and (G.coolStopT or 0) + dt or 0
      if RE.home(me.inPit, G.coolStopT, G.clock - G.finishedAt) then G.homeAt = G.clock end
    end
  end

  -- 1c. blue flags (NCR App.8 1.7 b/c, App.7 1.5) and the cool-down lap (REGS 2.8), races only
  if G.kind == "race" and running and not G.red and (not SET.get("standingStart") or G.startDone) then
    CX.guard("blue", function()
      G.bf, G.blue, G.cd = G.bf or BF.new(), G.blue or {}, G.cd or CDN.new()
      for i, si in pairs(snap) do
        local p0, best = si.lap + si.spline, nil
        if not G.finished[i] and not si.inPit then
          for j, sj in pairs(snap) do
            local d = (sj.lap + sj.spline) - p0          -- one lap up and physically behind = lapping it
            -- a car that hasn't done a lap can't be lapping anyone: at the start the cars still behind the line looked nearly a
            -- lap up on the ones over it, and those were shown a blue flag (seen in-game 2026-12-29)
            if j ~= i and not sj.inPit and sj.lap > (G.lapOffset or 0) and d > 0.5 and d < 1 then
              local g = (1 - d) * L / math.max(sj.speed / 3.6, 10)
              if not best or g < best then best = g end
            end
          end
        end
        local sig = BF.signal(best)
        G.blue[i] = sig
        if BF.atPost(G.bf, i, S.at(G.map, si.spline), sig) then
          decide(i, "ignoredBlue", "ignoring waved blue flags at 3 posts", "NCR Ch.12 App.8 1.7c")
        end
        if G.finished[i] then CDN.finished(G.cd, i) end
      end
      local prog = {}
      -- a finished car that has stopped (or is crawling) isn't a competitor to stay behind: passing it is no
      -- offence (seen in-game: four cars penalised for going past a car stopped at Abbey after the flag)
      for i, si in pairs(snap) do
        if G.finished[i] and not si.inPit and si.speed >= R.cooldownStoppedKmh then prog[i] = si.lap + si.spline end
      end
      for _, ps in ipairs(CDN.check(G.cd, prog, L)) do
        decide(ps.passer, "cooldownPass", ("passing %s after the chequered flag"):format(name(ps.passed)), "REGS 2.8 II")
      end
    end)
  end

  -- 1d. pit-lane speeding (REGS 2.7.4: 60 km/h): decided by the stewards once per pit visit
  if running then
    CX.guard("pitSpeed", function()
      G.pitSp = G.pitSp or {}
      -- AC's pit area runs on past the speed-limit line at the exit (seen in-game: AI "speeding" at 80 km/h as
      -- they accelerate out). So a breach is only decided when the car leaves the pit lane: speeding in the
      -- last R.pitSpeeding.exitGraceM before that point doesn't count.
      for i, sn in pairs(snap) do
        local ps = G.pitSp[i] or { overT = 0, cands = {} }
        G.pitSp[i] = ps
        if sn.inPit and not ac.getCar(i).isInPit then
          if not ps.was then ps.entry = sn.spline end
          ps.was = true
          -- AC's pit area starts before the speed-limit line too: the first R.pitSpeeding.entryGraceM don't count
          local fromEntry = ((sn.spline - (ps.entry or sn.spline)) % 1) * L
          if fromEntry > R.pitSpeeding.entryGraceM and sn.speed > R.pitLimitKmh + R.pitSpeeding.toleranceKmh then ps.overT = ps.overT + dt
          else ps.overT = 0 end
          if ps.overT >= R.pitSpeeding.overForS then ps.cands[#ps.cands + 1] = { kmh = sn.speed, spline = sn.spline } end
        elseif not sn.inPit then
          if ps.was then                         -- just left the pit lane: here is its exit
            G.pitExitSpline = sn.spline            -- remembered for NCR App.8 2.8 (rejoining under the SC)
            local top = nil
            for _, c in ipairs(ps.cands) do
              if ((sn.spline - c.spline) % 1) * L > R.pitSpeeding.exitGraceM then top = math.max(top or 0, c.kmh) end
            end
            if top then
              decide(i, "pitSpeeding", ("pit lane speeding, %.0f km/h (limit %d)"):format(top, R.pitLimitKmh), "REGS 2.7.4")
            end
          end
          ps.overT, ps.cands, ps.was = 0, {}, false
        end
      end
    end)
  end

  -- 1h. red flag in practice / qualifying (rc_redflag.lua)
  RRF.session(rcEnv(), dt, snap, L, running)

  -- 1g. marshals (races): AC's own recovery teleports a car stopped for ~20 s into its box and can retire it
  -- (seen in-game: red-flagged cars and the parked Safety Car). It is blocked for the whole race, and the
  -- marshals recover a car stopped on the track for R.marshal.recoverAfterS instead, the same for every car.
  -- Cars race control holds still on purpose must not be retired by AC (seen in-game: the parked Safety Car,
  -- red-flagged cars on the grid). physics.preventAIFromRetiring only lasts a while, so it's renewed every frame.
  -- Once the results are recorded AC gets its cars back: with both still held, its "session over" screen faded in and
  -- out for good instead of going to its results (seen in-game 2026-12-22, Oulton and Croft; the cause is our guess)
  if running and physics.preventAIFromRetiring and not G.reportWritten then
    CX.guard("noRetire", function()
      local keep = {}
      for i in pairs((G.sred and G.sred.held) or {}) do keep[i] = true end
      if G.scIndex then keep[G.scIndex] = true end
      for i in pairs((G.red and G.red.held) or {}) do keep[i] = true end
      if G.held and not G.startDone then for i in pairs(G.held) do keep[i] = true end end
      for i in pairs((G.scn and G.scn.stopped) or {}) do keep[i] = true end
      -- any car stopped on the track (e.g. queued behind an incident): AC retires stuck AI after ~30 s and
      -- puts it in its box (seen in-game, pit teleports blocked); the marshals decide what happens instead
      local sim = ac.getSim()
      for i = 0, sim.carsCount - 1 do
        local c = ac.getCar(i)
        if c and not keep[i] and (c.speedKmh or 0) < 5 and not CX.get(c, "isInPitlane", false)
            and not (G.out and G.out[i]) then keep[i] = true end
      end
      for i in pairs(keep) do physics.preventAIFromRetiring(i) end
    end)
  end

  if running then
    -- Not once the player has taken the flag: 5 s later AC fades out and sends their car to its box, and while that was
    -- refused it tried again every frame: the screen strobed and the car stood on its brakes on the track until the
    -- last car was home (Saad, 2026-12-29; measured in-game with and without the block)
    holdPitTeleports(not G.reportWritten and not G.finishedAt)
    if G.kind ~= "race" or G.startDone or not SET.get("standingStart") then
      CX.guard("marshals", function()
        G.recT = G.recT or {}
        for i, sn in pairs(snap) do
          -- under a red flag the cars wait at the grid (REGS 2.6.1): two were taken away while queuing for it (2026-12-23)
          local held = (G.red ~= nil) or (G.held and G.held[i] and not G.startDone)
            or (G.scn and G.scn.recover and G.scn.recover.i == i)   -- "stop my car": it restarts, not recovered
          -- a car waiting in a queue behind another stopped car isn't the incident: only the first is recovered
          local queued = false
          for j, sj in pairs(snap) do
            if j ~= i and not sj.inPit and sj.speed < 3 then
              local ahead = S.ahead(sn.spline, sj.spline, L)
              if ahead > 0 and ahead < R.marshal.queueM then queued = true end
            end
          end
          if not sn.inPit and not sn.retired and not held and not queued and not sn.finished and sn.speed < 3 then
            G.recT[i] = (G.recT[i] or 0) + dt
            if G.recT[i] >= R.marshal.recoverAfterS then
              G.recT[i] = 0
              physics.setGentleStop(i, false); AI.hold(i, false)
              if G.scn then G.scn.stopped[i] = nil end
              physics.teleportCarTo(i, "PIT")
              -- REGS 2.4.2 / 2.3.4: a car the marshals remove by mechanical means can't rejoin the session;
              -- parked in its box, classified on the laps it did (qualifying: any later lap isn't timed)
              G.out = G.out or {}
              G.out[i] = true
              say(("%s: car recovered by the marshals - out of the %s (REGS %s)"):format(name(i),
                G.kind == "race" and "race" or "session", G.kind == "race" and "2.4.2" or "2.3.4"), i == 0, true)
            end
          else
            G.recT[i] = 0
          end
        end
      end)
    end
  end

  -- test scenarios: once a stopped car has halted, hold it with no input; if AC moved it anyway, let go
  if G.scn and next(G.scn.stopped) then
    CX.guard("scnHold", function()
      for i, h in pairs(G.scn.stopped) do
        local c = ac.getCar(i)
        if c and c.isInPitlane then
          scnRelease(i); scnNote(name(i) .. " was moved to the pits by AC: hold released")
        elseif c and type(h) == "table" and h.phase == "braking" and c.speedKmh < 2 and c.isAIControlled then
          physics.setGentleStop(i, false); AI.hold(i, true); h.phase = "held"
        end
      end
    end)
  end

  -- 1f. contact (stewarding v2, contact.lua; NCR Ch.12 App.7 1.5 / 1.8): like real race control, an
  -- incident is noted at once, investigated once the consequence is known (R.contact.settleS) and decided a
  -- little later (R.contact.decideAfterS); every decision gives its reasons.
  if G.incidents and #G.incidents > 0 then
    CX.guard("contacts", function()
      local keep = {}
      for _, inc in ipairs(G.incidents) do
        local pair = ("%s / %s (%s)"):format(name(inc.a), name(inc.b), inc.post or "?")
        local mine = inc.a == 0 or inc.b == 0
        if not inc.v and G.clock - inc.t >= R.contact.settleS then
          local after = {}
          for k, i in ipairs({ inc.a, inc.b }) do
            local c = ac.getCar(i)
            after[k] = c and { speedKmh = c.speedKmh, racePos = c.racePosition, spun = CT.spun(c.look, c.velocity),
              off = (snap[i] or {}).off or false } or nil
          end
          local da, db = G.drivers[inc.a], G.drivers[inc.b]
          inc.v = CT.judge(inc.ea, inc.eb, after[1], after[2], { neutralised = inc.neutralised,
            repeatA = da and da.contactPenalties or 0, repeatB = db and db.contactPenalties or 0 })
          if inc.v.severity > 0 then say("Under investigation: incident " .. pair, mine, false) end
        end
        if inc.v and G.clock - inc.t >= R.contact.decideAfterS then
          local v = inc.v
          local culprit = v.atFault == "a" and inc.a or (v.atFault == "b" and inc.b or nil)
          local outcome = v.verdict == "nfa" and "no further action" or (v.verdict == "racing_incident" and
            "racing incident, no further action" or (v.verdict == "warning" and "warning" or "penalty"))
          local text = ("Incident %s: %s%s - %s%s"):format(pair, culprit and (name(culprit) .. " responsible, ") or "",
            outcome, v.reason, v.ref and (" (" .. v.ref .. ")") or "")
          G.contacts[#G.contacts + 1] = ("[%s] severity %d: %s"):format(fmtTime(sim.currentSessionTime), v.severity, text)
          ac.log("BRSCC RC: " .. text)
          local d = culprit and G.drivers[culprit]
          if d and (v.verdict == "warning" or v.verdict == "penalty") and not G.black[culprit] then
            local car = ac.getCar(culprit)
            local sn = v.verdict == "warning" and { kind = "warning" } or CT.sanction(G.kind, v.severity)
            local other = name(culprit == inc.a and inc.b or inc.a)
            local dec = ST.penalise(d, sn.kind, ctxFor(car), { seconds = sn.seconds, places = sn.places,
              reason = v.reason, ref = v.ref })
            if v.verdict == "penalty" then
              d.contactPenalties = (d.contactPenalties or 0) + 1
              if sn.kind == "time" then d.conductTimeS = (d.conductTimeS or 0) + (dec.seconds or 0) end
              if sn.kind == "dsq_session" then d.contactDsq = true end
            end
            apply(culprit, car, dec, ("causing a collision with %s (severity %d)"):format(other, v.severity))
          elseif v.severity > 0 then
            say(("Incident %s: %s"):format(pair, outcome), mine, false)
          end
          inc.done = true
        end
        if not inc.done then keep[#keep + 1] = inc end
      end
      G.incidents = keep
    end)
  end

  -- 2. hazards -> sector flags
  if running and G.kind == "race" and not G.greenSeen then G.greenSeen = true; D.raceStarted(G.det, snap) end
  -- not before a race starts: the grid is meant to be still. AC can show cars moving as it places them, which armed
  -- them as stopped cars and left the back of the grid under yellow until 0:14 (seen in-game, Cadwell 2026-12-18)
  local hazards, fresh = {}, {}
  if G.kind ~= "race" or running then hazards, fresh = D.hazards(G.det, snap, dt) end
  G.hazards = hazards
  local changed = F.update(G.flags, hazards, dt)
  for _, id in ipairs(fresh) do
    local h = snap[id]
    local post = G.map[S.at(G.map, h.spline)].name
    say(("Incident: %s stopped/off at %s - yellow flags"):format(name(id), post), false, false, "yellow")
  end
  if changed and not F.any(G.flags) and not (G.red or SR.isRed(G.sred) or G.scRestricted or G.neutralActive or (G.restartLine and G.restartLine[0])) then say("All sectors clear - green", false, false, "green") end

  -- 3. per-car flag level, yellow passes
  local ycars = {}
  for i, s in pairs(snap) do
    local lvl, k = F.levelFor(G.flags, s.spline, L)
    -- NCR App.8 1.8: waved green immediately AFTER the incident. A car that has passed every
    -- hazard in its own sector is racing again (only the next post's flag can still apply).
    local hzIn, allBehind = false, true
    for _, h in ipairs(hazards) do
      if h.id ~= i and S.at(G.map, h.spline) == k then
        hzIn = true
        if YP.delta(s.spline, h.spline, L) <= 0 then allBehind = false end
      end
    end
    s.pastHazard = hzIn and allBehind
    if s.pastHazard then
      local nk = S.next(G.map, k)
      lvl = (S.ahead(s.spline, G.map[nk].from, L) <= R.yellow.lookAheadM) and G.flags.level[nk] or 0
    end
    s.level = lvl
    if i == 0 then G.playerLevel, G.playerGreen = lvl, s.pastHazard or G.flags.green[k] == 1 end
    if G.kind == "qualifying" and lvl == 2 then G.doubleLap[i] = true end
    if not G.black[i] and not G.finished[i] then
      -- under the Safety Car there's no overtaking anywhere on the circuit (NCR App.8 2.6), not just in the
      -- yellow sectors: for the pass check every car is under a yellow
      local restart = G.restartLine and G.restartLine[i]
      if restart and (s.inPit or s.lap > restart) then G.restartLine[i], restart = nil, nil end
      local passLvl = (G.scRestricted or G.neutralActive) and math.max(lvl, 1) or lvl
      ycars[i] = { spline = s.spline, lap = s.lap, inPit = s.inPit, hazard = D.isHazard(G.det, i), level = passLvl,
        restart = restart, code60 = G.neutralActive == "code60", finished = s.finished }
    end
  end
  if running and not G.red then
    for _, ev in ipairs(YP.update(G.yp, ycars, L, sim.currentSessionTime / 1000)) do onPassEvent(ev, snap) end
  end

  -- 3b. driving standards without contact (conduct.lua): weaving, forcing off, unsafe rejoin, places gained
  -- off the track, brake tests, reversing, the Safety Car gap. Decided on the contact severity scale.
  if running and (G.startDone or G.kind ~= "race" or not SET.get("standingStart")) and not G.red then
    CX.guard("conduct", function()
      G.cd2 = G.cd2 or CD.new()
      G.prevLook = G.prevLook or {}
      local cars = {}
      for i, sn in pairs(snap) do
        local c = ac.getCar(i)
        local lat = nil
        pcall(function() lat = ac.worldCoordinateToTrack(c.position).x end)
        local pl, yaw = G.prevLook[i], 0
        if pl and dt > 0 then
          local d = math.max(-1, math.min(1, pl.x * c.look.x + pl.z * c.look.z))
          yaw = math.deg(math.acos(d)) / dt
        end
        G.prevLook[i] = { x = c.look.x, z = c.look.z }
        local fwd = c.velocity.x * c.look.x + c.velocity.y * c.look.y + c.velocity.z * c.look.z
        -- not after the flag, in qualifying too: slowing down is what it's for (seen in-game 2026-12-22, Oulton: a
        -- 5-place grid penalty for a "brake test" just past the qualifying flag)
        local eligible = not sn.inPit and not sn.retired and not sn.finished and not G.black[i]
          and not (G.out and G.out[i]) and not (G.scn and G.scn.stopped[i])
          -- nor while race control is waving it past the Safety Car (seen in-game: +5 s for how it "rejoined")
          and not (G.waving and G.waving[i]) and not (G.goingRound and G.goingRound[i])
        local calm = eligible and (sn.level or 0) == 0 and not D.isHazard(G.det, i) and not G.scRestricted
          and not G.neutralKmh and AI.capOf(i) == nil
        cars[i] = { spline = sn.spline, lap = sn.lap, kmh = sn.speed, fwdMs = fwd, lat = lat, yawDegS = yaw,
          off = sn.off, eligible = eligible, calm = calm }
        -- Judge against earlier clean samples before learning this frame.
      end
      local events = CD.update(G.cd2, cars, dt, { now = G.clock, L = L, scLead = G.scQueueLead,
        scLeadClose = G.scLeadGap ~= nil and G.scLeadGap <= R.sc.linedUpGapM, waved = G.waving,
        -- the 5 car lengths apply while the SC leads (App.8 2.6); with its lights off the leader sets the pace and
        -- the queue opens up behind it (2.11), so nobody is judged on the gap then (seen in-game: warnings on the in-lap)
        sc = G.scOnTrack and G.scState and G.scState.phase == "deployed" })
      for i, sample in pairs(cars) do
        if sample.calm and sample.lap >= 1 and not sample.off then CD.learn(G.cd2, i, sample.spline, sample.kmh) end
      end
      for _, e in ipairs(events) do
        local i, car, d = e.car, ac.getCar(e.car), G.drivers[e.car]
        local other = e.other and name(e.other) or nil
        if e.giveBack then
          say(("%s: %s (%s) - give the place back to %s"):format(name(i), e.reason, e.ref, other), i == 0, true)
        elseif e.kind == "forcing_off" and CT.between(G.incidents, i, e.other) then
          -- they touched: the contact is under investigation and that decision covers it. One incident, one penalty
          -- (seen in-game 2026-12-23, Anglesey: +5 s for forcing off and +5 s for the collision)
          G.log[#G.log + 1] = ("[%s] %s: %s (%s) - decided with the contact"):format(fmtTime(sim.currentSessionTime), name(i), e.reason, other)
        elseif car and d then
          -- the same scale as contact: +1 for a repeat offence this session, sanction per session (REGS 4.2.2)
          local sev = math.min(4, e.severity + ((d.contactPenalties or 0) > 0 and 1 or 0))
          local sn = sev <= 1 and { kind = "warning" } or CT.sanction(G.kind, sev)
          local dec = ST.penalise(d, sn.kind, ctxFor(car), { seconds = sn.seconds, places = sn.places, reason = e.reason, ref = e.ref })
          if sev >= 2 then
            d.contactPenalties = (d.contactPenalties or 0) + 1
            if sn.kind == "time" then d.conductTimeS = (d.conductTimeS or 0) + (dec.seconds or 0) end
            if sn.kind == "dsq_session" then d.contactDsq = true end
          end
          G.contacts[#G.contacts + 1] = ("[%s] severity %d: %s - %s%s (%s)"):format(fmtTime(sim.currentSessionTime), sev,
            name(i), e.reason, other and (" (" .. other .. ")") or "", e.ref)
          apply(i, car, dec, e.reason .. (other and (" (" .. other .. ")") or "") .. " - " .. e.ref)
        end
      end
    end)
  end

  -- 4. per car: track limits, laps, pit lane, finish, AI
  for _, car in ac.iterateCars() do CX.guard("car " .. car.index, function()
    local i = car.index
    local s, d, pv = snap[i], G.drivers[i], G.prev[i]
    if not s then return end   -- the Safety Car (not in the snapshot): driven by the SC block, never judged
    if not d then d = ST.newDriver(i); G.drivers[i] = d; G.laps[i] = {}; G.tlLaps[i] = {} end
    local ctx = ctxFor(car)

    if car.isAIControlled then
      TZ.sample(G.tlu, i, s.spline * L, s.beyond or s.wheelsOut, dt, running and not G.red and not s.inPit and s.speed > 30
        and (s.level or 0) == 0 and not D.isHazard(G.det, i) and not G.scRestricted and not G.neutralKmh and not G.finished[i])
    end
    local det = G.det.cars[i]
    if det and (det.tlOutT or 0) == 0 and (s.beyond or s.wheelsOut) >= R.trackLimitWheels then
      -- forced off (NCR App.7 1.6 "justifiable reason"): hit by another car just before, or avoiding a car ahead
      local haz
      for _, h in ipairs(G.hazards or {}) do
        if h.id ~= i then
          local dist = S.ahead(s.spline, h.spline, sim.trackLengthM)
          if dist < 800 and (not haz or dist < haz) then haz = dist end
        end
      end
      det.entryReason = D.justified(G.clock, G.hitAt and G.hitAt[i], haz)
        or (G.cd2 and CD.squeezed(G.cd2, i, G.clock) and "forced off by a car moving across") or nil
    end
    local breach = running and not G.red and not G.black[i] and not G.finished[i] and D.trackLimit(G.det, i, s, dt)
    if breach then
      local why = det and det.entryReason
      if why then
        breach = false
        G.log[#G.log + 1] = "[" .. fmtTime(sim.currentSessionTime) .. "] " .. name(i) ..
          ": off the track, " .. why .. " - justifiable, not a breach (NCR App.7 1.6)"
        ac.log("BRSCC RC: " .. G.log[#G.log])
        if not car.isAIControlled then say("Off the track: " .. why .. " - not counted as track limits (NCR App.7 1.6)", true) end
      end
    end
    if breach then
      G.tlWatch = G.tlWatch or {}
      G.tlWatch[i] = true
    end
    -- the circuit's own line, or a breach (tlzones.lua, OURS)? Watched until the car is back: it may go wider, or stay
    -- out past the end of the spot
    breach = false
    if G.tlWatch and G.tlWatch[i] then
      local at, wide, mode = s.spline * sim.trackLengthM, s.beyond or s.wheelsOut, SET.get("trackLimitMode")
      if wide < R.trackLimitWheels then G.tlWatch[i] = nil
      elseif mode == "situation" then
        if TZ.unknown(G.tlu, at) then
          G.tlWatch[i] = nil
          G.log[#G.log + 1] = "[" .. fmtTime(sim.currentSessionTime) .. "] " .. name(i) ..
            ": wide at " .. G.map[S.at(G.map, s.spline)].name .. " - not judged, this circuit's line isn't known there yet"
        elseif not TZ.isLine(G.tlu, at, wide) then breach, G.tlWatch[i] = true, nil end
      else breach, G.tlWatch[i] = true, nil end
    end
    if breach and SET.get("trackLimitMode") == "lenient" then
      -- a spot several cars cross is the circuit's racing line, not an offence
      local at = s.spline * sim.trackLengthM
      if TZ.exempt(G.tlz, at) then breach = false
      else
        local spot = TZ.note(G.tlz, i, at)
        if spot then
          saveTlZones()
          say(("Track limits: %s is taken by several cars - treated as the racing line from now on")
            :format(G.map[S.at(G.map, s.spline)].name), false)
        end
      end
    end
    if breach then
      G.tlLaps[i][car.lapCount] = true
      if G.exc[i] then G.exc[i].counted = true end
      local out = ST.trackLimits(d, ctx)
      if out.action == "held" then
        G.log[#G.log + 1] = "[" .. fmtTime(sim.currentSessionTime) .. "] " .. name(i) ..
          ": track limits breach noted - not escalated, previous signal not yet shown (App.7 1.11)"
      end
      if out.action == "warning" then G.bwUntil[i] = sim.currentSessionTime + 15000 end
      if out.action ~= "none" and out.action ~= "held" then
        apply(i, car, out.decision, "track limits" .. (out.count and (" #" .. out.count) or "") .. " (NCR App.7 1.11)")   -- no count in qualifying
      end
      if G.kind == "race" and out.action == "none" then
        say(("%s: track limits #1 - noted"):format(name(i)), not car.isAIControlled)
      end
    end

    if pv then
      if car.lapCount > pv.lap and not G.finished[i] and not G.red then                        -- lap completed
        local lapIdx = pv.lap
        local deleted = d.deletedLaps[lapIdx]
        if G.kind == "qualifying" and G.doubleLap[i] and not deleted then
          d.deletedLaps[lapIdx], deleted = true, true
          apply(i, car, { kind = "lap_deleted", lap = lapIdx }, "lap set through double yellow")
        end
        G.doubleLap[i] = nil
        -- practice / qualifying: a lap the red flag fell in, or done after the marshals recovered the car
        -- (REGS 2.3.4: "will not be timed"), doesn't count
        if G.kind ~= "race" and not deleted then
          local why = (G.sred and not SR.lapCounts(G.sred, i)) and "lap under the red flag"
            or ((G.out and G.out[i]) and "lap after the car was recovered by the marshals (REGS 2.3.4)") or nil
          if why then
            d.deletedLaps[lapIdx], deleted = true, true
            if G.kind == "qualifying" then apply(i, car, { kind = "lap_deleted", lap = lapIdx }, why) end
          end
        end
        G.cross = G.cross or {}
        G.cross[i] = G.cross[i] or {}
        G.cross[i][car.lapCount - (G.lapOffset or 0)] = sim.currentSessionTime
        G.lapAt = G.lapAt or {}; G.lapAt[i] = G.clock
        G.laps[i][#G.laps[i] + 1] = { lap = lapIdx, ms = car.previousLapTimeMs,
          valid = car.isLastLapValid and not deleted and not G.tlLaps[i][lapIdx] }
        apply(i, car, ST.onLap(d, ctx), "drive-through not served within 3 laps (NCR App.10 2.1)")
      end
      if not G.red and pv.inPit and not car.isInPitlane and #d.pending > 0 and not G.black[i] then   -- left the pit lane
        local p = ST.served(d, d.pending[1].kind)
        if p then
          say(("%s: %s served"):format(name(i), p.kind == "stop_go" and "stop-go" or "drive-through"), not car.isAIControlled)
          if car.isAIControlled then AI.pitDone(i) end
        end
      end
    end

    -- the flag counts with the lap that took it. AC can raise isRaceFinished a frame before that lap is counted (seen
    -- in-game 2026-12-22: the lap was lost, and counting it then looked like crossing the line again: +5 s)
    local flagged = G.kind == "race" and (car.isRaceFinished or (G.flagged and G.flagged[i])) and not G.finished[i] and not (G.out and G.out[i]) and not G.red
    if flagged then
      G.flagAt = G.flagAt or {}
      G.flagAt[i] = G.flagAt[i] or { clock = G.clock, time = sim.currentSessionTime }
      local lapped = G.lapAt and G.lapAt[i] and G.clock - G.lapAt[i] <= R.finishSettleS
      flagged = lapped or G.clock - G.flagAt[i].clock >= R.finishSettleS
    end
    if flagged then
      G.finished[i] = G.flagAt[i].time
      if i == 0 then
        G.finishedAt = G.clock
        if G.overMs then say("Chequered flag. Cool-down lap: slow down, no overtaking, back to the pit lane (REGS 2.8)", true) end
      end
      G.finishLap = G.finishLap or {}
      G.finishLap[i] = car.lapCount
      ST.onFinish(d, ctx)
    end
    -- REGS 2.3.5 / 2.4.3: after the flag, cross the finish line only once. Races: no lap after the one that
    -- took the flag; qualifying: one crossing after the clock ran out (G.qualiEndLaps, set in qualiOver).
    G.crossedOnce = G.crossedOnce or {}
    if not G.crossedOnce[i] and not s.inPit and not G.red then
      local limit = (G.kind == "race" and G.finishLap and G.finishLap[i])
        or (G.kind == "qualifying" and G.qualiEndLaps and G.qualiEndLaps[i] and G.qualiEndLaps[i] + 1) or nil
      if limit and car.lapCount > limit then
        G.crossedOnce[i] = true
        -- an AI car goes where race control sends it: if AC's AI misses the pit lane, that's not the driver's offence
        if not car.isAIControlled and not (i == 0 and testDriver) then decide(i, "extraCrossing", "crossing the finish line again after the flag",
          G.kind == "race" and "REGS 2.4.3" or "REGS 2.3.5") end
      end
    end

    -- the test driver (AC's autopilot in my car) obeys race control's caps like the AI: it stands in for me
    -- obeying the flags (seen in-game: it raced on at full pace under Code 60 and collected +10 s three times)
    if car.isAIControlled or (i == 0 and testDriver) then
      if G.black[i] or (G.out and G.out[i]) or (G.overMs and G.finished[i] and car.isInPit) then   -- AC would send a finished car out again
        AI.parkIfInBox(i, car)
      else
        -- nearest car physically ahead, nearest hazard ahead
        local gap, aheadKmh, hz = nil, nil, nil
        for j, o in pairs(snap) do
          if j ~= i and not o.inPit then
            local dist = S.ahead(s.spline, o.spline, L)
            -- not a car that owes this one its place: it may go by, even under the yellow (App.8 1.10). Held behind it
            -- the two crept round together at 30 km/h, a yellow going with them (seen in-game 2026-12-22, Cadwell)
            local owesMe = (G.yp.open[j] and G.yp.open[j][i]) or (G.cd2 and CD.owes(G.cd2, j) == i)
            -- nor a car stopped on the track: it's driven round, not followed (four cars sat behind one under the Safety
            -- Car: seen in-game 2026-12-23, Silverstone)
            local stopped = D.isHazard(G.det, j)
            if dist > 0 and dist < 400 and not owesMe and not stopped and (not gap or dist < gap) then gap, aheadKmh = dist, o.speed end
          end
        end
        local hzId
        for _, h in ipairs(hazards) do
          local dist = S.ahead(s.spline, h.spline, L)
          if h.id ~= i and (not hz or dist < hz) then hz, hzId = dist, h.id end
        end
        -- stuck behind a stopped car: steer round it on its open side (R.goRound), back to the line once past
        if physics.setAISplineOffset and ac.worldCoordinateToTrack and car.isAIControlled then
          G.dodge = G.dodge or {}
          local near = hz and hz < R.goRound.withinM and not s.inPit and not (G.waving and G.waving[i])
            and not (G.scn and G.scn.stopped[i])
          if near and s.speed < R.goRound.belowKmh and G.dodge[i] ~= hzId then
            CX.guard("goRound", function()
              local x = ac.worldCoordinateToTrack(ac.getCar(hzId).position).x
              physics.setAISplineOffset(i, x > 0 and -R.goRound.offset or R.goRound.offset, true)
              G.dodge[i] = hzId
            end)
          elseif G.dodge[i] and not near then
            G.dodge[i] = nil
            CX.guard("goRound", physics.setAISplineOffset, i, 0, false)
          end
        end
        -- under the Safety Car it is the car ahead for whoever is right behind it (not in the snapshot)
        local waved = G.waving and G.waving[i]
        local underSC = G.scOnTrack and G.scSpline and not s.inPit and not G.finished[i]
        if underSC and not waved then
          local d = S.ahead(s.spline, G.scSpline, L)
          if d > 0 and (not gap or d < gap) then gap, aheadKmh = d, ac.getCar(G.scIndex).speedKmh end
        end
        -- a waved car / pit rejoiner has reached the queue: normal queue pace from here (2.7, 2.8)
        if G.goingRound and G.goingRound[i] and (not underSC or (gap and gap <= R.sc.queue.catchUpFromM)) then
          G.goingRound[i] = nil
        end
        -- NCR App.8 2.8: leaving the pit lane under the SC only when the queue isn't about to pass or passing
        -- the pit exit; held near the end of the pit lane until then (AC's forced-braking counter, renewed)
        local scDeployed = G.scOnTrack and G.scState and G.scState.phase == "deployed"
        if s.inPit and not car.isInPit and scDeployed and G.pitExitSpline and i ~= G.scIndex
            and S.ahead(s.spline, G.pitExitSpline, L) <= R.sc.pitExitBeforeM then
          local q = { G.scSpline }
          for j, sj in pairs(snap) do if j ~= i and not sj.inPit and not G.finished[j] then q[#q + 1] = sj.spline end end
          G.pitHeld = G.pitHeld or {}
          if not NT.pitExitClear(q, G.pitExitSpline, L) then
            if not G.pitHeld[i] then say(("%s held at the pit exit: the Safety Car queue is passing (NCR App.8 2.8)"):format(name(i))) end
            physics.setAIStopCounter(i, 2); G.pitHeld[i] = true
          elseif G.pitHeld[i] then
            physics.setAIStopCounter(i, 0); physics.awakeCar(i)
            G.pitHeld[i] = nil
            G.goingRound = G.goingRound or {}; G.goingRound[i] = true
          end
        elseif G.pitHeld and G.pitHeld[i] then
          physics.setAIStopCounter(i, 0); physics.awakeCar(i); G.pitHeld[i] = nil
        end
        local gb = nil
        local victim = YP.target(G.yp, i)
        if victim and G.kind == "race" and snap[victim] then gb = snap[victim].speed end
        -- a place gained off the track (App.7 1.7): the AI was told to give it back, so it lifts and lets the car by.
        -- Without this it could never comply, and was always penalised (seen in-game 2026-12-22)
        local owed = G.kind == "race" and G.cd2 and not G.finished[i] and CD.owes(G.cd2, i)
        local so = owed and snap[owed]
        if so and not D.isHazard(G.det, owed) and S.ahead(so.spline, s.spline, L) <= R.conduct.giveBackWithinM then
          gb = math.min(gb or math.huge, so.speed)
        end
        -- and it keeps to one side while the other car is close behind (not while the Safety Car is waving cars by)
        if physics.setAISplineOffset then
          local to = snap[victim] or so
          local aside = gb and to and not G.scRestricted and S.ahead(to.spline, s.spline, L) <= R.aiYellow.giveBackAsideM or false
          G.aside = G.aside or {}
          if aside ~= (G.aside[i] or false) then
            G.aside[i] = aside
            CX.guard("giveBackSide", physics.setAISplineOffset, i, aside and R.aiYellow.giveBackOffset or 0, aside)
          end
        end
        if #d.pending > 0 then AI.requestPit(i) end
        -- qualifying's flag: into the pit lane (REGS 2.3.5). AC's AI just carries on lapping, and was reprimanded for it
        -- and a race's (REGS 2.8): the whole field cruised round, crossed the line again and got +5 s each (Oulton)
        if s.finished and not s.inPit and car.isAIControlled then AI.requestPit(i) end
        local heldByRC = (G.held and G.held[i] and not G.startDone) or (G.red and G.red.held[i])
        if G.kind == "race" and R.aiPitGuard and not G.finished[i] and not heldByRC then
          local sess = ac.getSession(sim.currentSessionIndex)
          local lapsLeft
          if sess and not sess.isTimedRace and (sess.laps or 0) > 0 then
            lapsLeft = math.max(0, sess.laps - car.lapCount)
          else
            lapsLeft = math.ceil(timeLeftMs() / 1000 / math.max(60, CX.get(car, "bestLapTimeMs", 0) / 1000)) + 1
          end
          local msg = AI.pitGuard(i, car, { lapsLeft = lapsLeft, rcWantsPit = #d.pending > 0 or (G.scn and G.scn.pit[i]) or false,
            fallbackFpl = (sim.trackLengthM or 0) / 1000 * R.aiFallbackFuelLPerKm,
            now = sim.currentSessionTime / 1000, dt = dt })
          if msg then note(("%s: %s"):format(name(i), msg)) end
        end
        AI.apply(i, car, { spaced = G.finished[i] ~= nil, level = (G.finished[i] or s.inPit or D.isHazard(G.det, i)) and 0 or s.level, hazardAheadM = hz,
          aheadGapM = gap, aheadKmh = aheadKmh, giveBackKmh = gb,
          queueScKmh = (underSC and not waved) and ac.getCar(G.scIndex).speedKmh or nil,
          queueCatchUpKmh = (G.goingRound and G.goingRound[i]) and R.sc.roundKmh or nil,
          followGapM = underSC and R.scMaxGapCarLengths * R.carLengthM or nil,
          paceKmh = TS.cap(G.scn or TS.new(), i, ((G.red or (G.sred and G.sred.phase == "red")) and R.redFlag.slowKmh)
            -- the pit lane: REGS 2.7.4 60 km/h; AC's own pit limiter is 80 km/h (car.speedLimiter), so the
            -- AI is held to the limit like a driver on the limiter (seen in-game: AI pit stops at 80)
            or (s.inPit and not ac.getCar(i).isInPit and (R.pitLimitKmh - R.pitSpeeding.aiMarginKmh))
            -- behind the Safety Car: the car right behind it at its pace, the rest catch up to the queue
            -- (NCR App.8 2.6: line up within 5 car lengths, no overtaking)
            or (waved and R.sc.wavePassKmh)                                   -- waved past the SC (App.8 2.7)
            -- every car may close up at catch-up pace; within the 5 car lengths AI.apply matches the car ahead
            -- (the SC for the first in the queue). Capped at the SC's own pace, the first car never closed
            -- the gap (seen in-game)
            or (underSC and R.sc.catchUpKmh)
            or (G.scRestricted and not G.scOnTrack and not s.inPit and not G.finished[i] and R.sc.boardKmh)     -- SC boards out, SC not yet out
            or (G.neutralKmh and not s.inPit and not G.finished[i] and G.neutralKmh)   -- Code 60 / FCY
            or (G.finished[i] and math.min(RE.coolKmh(S.ahead(0, s.spline, L)), RE.followKmh(gap, aheadKmh)))                        -- cool-down lap (REGS 2.8)
            or ((G.blue and G.blue[i] == "waved") and math.max(40, car.speedKmh * R.blue.yieldFactor))   -- App.7 1.5
            or nil) })
        -- AC's autopilot ignores setAITopSpeed (seen in-game: the test driver ran the pit lane at AC's 80 and
        -- raced on after the flag), so the test driver is braked down to its cap instead. Testing aid only.
        local cap = i == 0 and testDriver and AI.capOf(0)
        if cap and car.speedKmh > cap + 2 and physics.forceUserBrakesFor then
          physics.forceUserBrakesFor(0.1, math.min(0.8, math.max(0.15, (car.speedKmh - cap) / 25)))
        end
      end
    end

  end)
    -- always advance the previous-frame state, even if this car's processing failed
    G.prev[car.index] = { lap = car.lapCount, inPit = car.isInPitlane }
  end

  -- trace (2 Hz) for tuning: data/trace.csv next to the report
  G.traceT = G.traceT + dt
  if running and G.traceT >= 0.5 and #G.trace < 200000 then
    G.traceT = 0
    for i, s in pairs(snap) do CX.guard("trace", function()
      local c = ac.getCar(i)
      G.trace[#G.trace + 1] = ("%.1f,%d,%d,%.4f,%d,%.1f,%s,%d,%d,%d,%d,%d,%d,%.2f,%.3f,%.0f,%.3f"):format(
        sim.currentSessionTime / 1000, i, c.isAIControlled and 1 or 0, s.spline, s.lap, s.speed,
        AI.capOf(i) and ("%.0f"):format(AI.capOf(i)) or "", s.level or 0, D.isHazard(G.det, i) and 1 or 0,
        s.wheelsOut, s.inPit and 1 or 0, c.isInPit and 1 or 0, CX.get(c, "isRequestingPitStop", false) and 1 or 0,
        CX.get(c, "fuel", -1), CX.get(c, "fuelPerLap", -1), CX.get(c, "engineLifeLeft", -1), CX.get(c, "gearboxDamage", -1))
    end) end
  end

  -- 5. player's HUD flag (AC can show Caution / Stop / ReturnToPits natively)
  local me = snap[0]
  if me and R.useACFlagOverride then
    local flag = ac.FlagType.None
    if G.black[0] then flag = ac.FlagType.Stop
    elseif me.level > 0 then flag = ac.FlagType.Caution
    elseif #G.drivers[0].pending > 0 then flag = ac.FlagType.ReturnToPits end
    if flag ~= G.lastFlag then
      physics.overrideRacingFlag(flag)
      G.lastFlag = flag
    end
  end

  -- 6. end of session
  -- races end by our own check: AC raises isSessionFinished as soon as the PLAYER finishes, which would
  -- classify everyone behind before they cross the line. Qualifying: AC never raises it for Lua apps.
  local over
  if G.kind == "race" then over = raceOver() or (sim.isSessionFinished and next(G.finished) == nil and not G.flagAt)
  elseif G.kind == "qualifying" then over = sim.isSessionFinished or qualiOver()
  else over = sim.isSessionFinished end
  if G.redDeclared and not G.countback then
    G.countback = {}
    for i in pairs(snap) do
      local n, time = RF.countedCrossing((G.cross or {})[i], G.red.leaderLaps)
      local lap, d = n + (G.lapOffset or 0), G.drivers[i]
      ST.rollBackTrackLimits(d, lap)
      G.black[i] = d.dsq or nil
      if not G.red.running[i] then time = nil end
      if time then ST.onFinish(d, ctxFor(ac.getCar(i))) end
      G.countback[i] = { lap = lap, time = time }
    end
    G.resultsAt = nil
  end
  if ((over and not G.red) or G.redDeclared or G.amend) and not (G.incidents and #G.incidents > 0) then
    if not G.retryAt or G.clock >= G.retryAt then
      if not CX.guard("saveResults", writeReport) then
        G.retryAt = G.clock + R.saveRetryS
        say("Results save failed. Holding the session and retrying.", true, true)
      end
    end
  end
end

-- HUD view model -------------------------------------------------------------------------
-- One view table feeds every HUD window (hud_panels.lua); practice and race mode only differ in
-- which panels draw, so race mode can grow without touching the race-control logic.
local function short(i)
  local n = name(i)
  return n:match("(%S+)$") or n
end

local function lapTime(ms) if not ms or ms <= 0 then return nil end return fmtLap(ms) end

local function trackLimitsText(d, car)
  local n = d.trackLimits
  if G.kind == "qualifying" then
    local del = 0
    for _ in pairs(d.deletedLaps) do del = del + 1 end
    return ("%d lap%s deleted"):format(del, del == 1 and "" or "s"), false
  end
  if G.kind ~= "race" then return n > 0 and (n .. " noted (practice)") or "clean", false end
  if n == 0 then return "clean · next breach: noted", false end
  local nx = R.trackLimitsLadder[n + 1]
  if not nx then return "6 of 6 · disqualified", true end
  local what = ({ none = "noted", warning = "warning (black/white)", time = nx.seconds and ("+" .. nx.seconds .. " s"),
    drive_through = "DRIVE-THROUGH", black = "BLACK FLAG" })[nx.action] or nx.action
  local held = d.tlHoldUntilLap and car.lapCount < d.tlHoldUntilLap
  return ("%d of 6 · next: %s%s"):format(n, what, held and " (after the line)" or ""),
    nx.action == "drive_through" or nx.action == "black"
end

-- Settings > Display > "Preview every signal": when it started (session clock)
local function buildView()
  local me = ac.getCar(0)
  local L = sim.trackLengthM
  local d = G.drivers[0]
  local now = G.clock
  local s = SET.get("hudScale")
  local ui_ = 1   -- uiScale lives on ac.StateUi (ac.getUI()), not on the sim state
  pcall(function() ui_ = ac.getUI().uiScale or 1 end)
  if not ui_ or ui_ <= 0 then ui_ = 1 end
  local v = { scale = s, W = CX.get(sim, "windowWidth", 1920) / ui_, H = CX.get(sim, "windowHeight", 1080) / ui_,
    mode = SET.get("hudMode"), t = now }

  v.scale = A2.scale(s, v.W, v.H)
  -- course flag at the player's position (same logic the AI obeys)
  local lvl, k = F.levelFor(G.flags, me.splinePosition, L)
  if G.playerLevel ~= nil then lvl = G.playerLevel end
  local post = G.map[k].name
  local postNo = tonumber(post:match("Post (%d+)"))
  local hazAhead = nil
  for _, h in ipairs(G.hazards or {}) do
    local dist = S.ahead(me.splinePosition, h.spline, L)
    if h.id ~= 0 and dist < 800 and (not hazAhead or dist < hazAhead) then hazAhead = dist end
  end
  local where = post .. (hazAhead and (" · incident %d m ahead"):format(math.floor(hazAhead / 10 + 0.5) * 10) or "")
  local course = nil
  if lvl == 2 then
    course = { lamps = { "yellow", "yellow" }, title = "DOUBLE YELLOW", line1 = "Slow · be ready to stop · NO OVERTAKING", line2 = where, post = postNo }
  elseif lvl == 1 then
    course = { lamps = { "yellow" }, title = "YELLOW", line1 = "Slow down · NO OVERTAKING", line2 = where, post = postNo }
  elseif G.playerGreen then
    course = { lamps = { "green" }, title = "GREEN", line1 = "Track clear · racing resumes", line2 = post, post = postNo }
  end

  -- personal boards (black flag > drive-through > black/white)
  local num = G.numbers[0] or "?"   -- your race number, from the skin (racenum.lua)
  local personal = nil
  local pend = d and d.pending[1]
  if G.black[0] then
    personal = { lamps = { "black" }, number = num, title = "BLACK FLAG", line1 = "Pit this lap · report to the Clerk of the Course", line2 = "Disqualified" }
  elseif pend then
    local left = math.max(0, R.serveWithinLaps - (me.lapCount - pend.notifiedLap))
    personal = { lamps = { "number" }, number = num, title = pend.kind == "stop_go" and "STOP-GO" or "DRIVE-THROUGH",
      line1 = ("Enter the pit lane within %d lap%s · %d km/h"):format(left, left == 1 and "" or "s", R.pitLimitKmh),
      line2 = "NCR Ch.12 App.10" }
  elseif G.bwUntil[0] and sim.currentSessionTime < G.bwUntil[0] then
    personal = { lamps = { "bw" }, number = num, title = "BLACK / WHITE", line1 = "Track limits warning", line2 = "next breach: +5 s" }
  end
  v.flag = course or personal          -- course flags are safety-critical: they take the big panel
  if G.scState and NT.scActive(G.scState) and not G.red then
    v.flag = { lamps = { "yellow", "sc" }, inLap = G.scState.phase == "in_lap", title = G.scState.phase == "in_lap" and "SAFETY CAR IN THIS LAP" or "SAFETY CAR",
      line1 = "No overtaking · close up behind the Safety Car", line2 = "NCR App.8 Art.2" }
  end
  local nv = G.neutralView
  if nv and not G.red then
    if nv.kind == "code60" then
      v.flag = { lamps = { "purple" }, title = nv.phase == "countdown" and "CODE 60 IN 15 S" or
        (nv.phase == "ending" and "CODE 60 · PREPARE TO GO GREEN" or "CODE 60"),
        line1 = "60 km/h · no overtaking", line2 = "NCR App.8 Art.3" }
    else
      v.flag = { lamps = { "yellow" }, title = nv.phase == "ending" and "FCY · PREPARE TO GO GREEN" or "FULL COURSE YELLOW",
        line1 = "80 km/h · no overtaking · single file", line2 = "NCR App.8 Art.4" }
    end
  end
  if G.restartLine and G.restartLine[0] and not nv and not G.scRestricted and lvl == 0 then
    v.flag = { lamps = { "green" }, title = "RESTART", line1 = "No overtaking until you cross the control line" }
  end
  if G.red then v.flag = { lamps = { "red" }, title = "RED FLAG", line1 = "Slow down · no overtaking · return to the grid",
    line2 = "REGS 2.6.1 · the grid is parc ferme" } end
  if SR.isRed(G.sred) then v.flag = { lamps = { "red" }, title = "RED FLAG", line1 = "Slow down · no overtaking · return to the pit lane",
    line2 = G.sred.phase == "ended" and "Session not resumed (REGS 2.3.1)" or "REGS 2.6.1 · laps under the red don't count" } end
  if G.red or SR.isRed(G.sred) or nv or G.scRestricted or (G.restartLine and G.restartLine[0]) then
    v.globalFlag = v.flag
    if lvl > 0 and not G.red and not SR.isRed(G.sred) then
      v.globalFlag.line2 = (lvl == 2 and "Double yellow · " or "Yellow · ") .. where
    end
  end
  local blue = G.blue and G.blue[0]
  if not v.flag and blue then
    v.flag = { lamps = { "blue" }, title = blue == "waved" and "BLUE FLAG · WAVED" or "BLUE FLAG",
      line1 = blue == "waved" and "A faster car is trying to pass: let it by" or "A faster car is close behind",
      line2 = "NCR App.8 1.7" }
  end
  local sv = G.startView
  if sv and not G.startDone then
    if sv.greenLap then v.flag = { lamps = { "green" }, title = "GREEN FLAG LAP", line1 = "Pole sets the pace · no overtaking",
      line2 = "Form up on your grid slot" }
    elseif sv.board then v.flag = { lamps = {}, title = sv.board .. " BOARD",
      line1 = sv.board == "5 SEC" and "The grid is complete" or (sv.board == "1 MIN" and "Clear the grid" or "Final checks") }
    elseif sv.lights == "red" then v.flag = { lamps = {}, title = "RED LIGHTS", line1 = "Hold the car still · lights out in 2-7 s" } end
  end

  -- track strip
  local segs = {}
  for i = 1, #G.map do segs[i] = { level = G.flags.level[i], green = G.flags.green[i] == 1 } end
  local cars = {}
  for _, c in ac.iterateCars() do
    if c.index ~= 0 and not c.isInPitlane then cars[#cars + 1] = { s = c.splinePosition, hazard = D.isHazard(G.det, c.index) } end
  end
  v.strip = { posts = G.map, segs = segs, cars = cars, me = me.splinePosition, postName = post }

  v.ticker = A2.message(G)

  -- race info
  local sess = ac.getSession(sim.currentSessionIndex)
  -- the competitors in AC's race order, the Safety Car left out (AC counts it as a car)
  local order = {}
  for _, c in ac.iterateCars() do if not isSC(c.index) and (c.racePosition or 0) > 0 then order[#order + 1] = c end end
  -- outside a race: by the best valid lap, as the results are. AC's order and best laps still count the ones race
  -- control deleted (seen in-game 2026-12-23, Silverstone: gaps of "+-6.477", and the wrong order)
  local valid = {}
  if G.kind ~= "race" then for _, c in ipairs(order) do valid[c.index] = bestValid(c.index) end end
  table.sort(order, function(a, b)
    if next(G.finished) and G.kind == "race" then
      local function at(c)
        local i = c.index
        return { laps = G.finished[i] and G.finishLap and G.finishLap[i] or c.lapCount + c.splinePosition, time = G.finished[i] }
      end
      local p, q = at(a), at(b)
      if RE.before(p, q) ~= RE.before(q, p) then return RE.before(p, q) end
    end
    local x, y = valid[a.index] or math.huge, valid[b.index] or math.huge
    if x ~= y then return x < y end
    return a.racePosition < b.racePosition
  end)
  local myPlace
  for k, c in ipairs(order) do if c.index == 0 then myPlace = k end end
  local r = { total = #order > 0 and #order or sim.carsCount }
  local timed = not sess or sess.isTimedRace or G.kind ~= "race"
  if G.kind == "race" then
    r.pos = myPlace or me.racePosition
    r.leader = r.pos == 1
    if not timed and sess.laps > 0 then
      local off = G.lapOffset or 0              -- the green-flag lap, which AC counts
      local total = sess.laps - off
      r.lapText = ("LAP %d / %d"):format(math.max(1, math.min(me.lapCount + 1 - off, total)), total)
      local togo = total - math.max(0, me.lapCount - off)
      r.subText = togo <= 1 and "Final lap" or (togo .. " laps to go")
    else
      r.lapText = ("LAP %d"):format(me.lapCount + 1)
      r.subText = G.finishedAt and "Finished" or timeLeftMs() > 0 and fmtTime(timeLeftMs()) .. " left" or "Final lap"
    end
    -- interval timing to the cars either side in the race order
    local ca, cb = myPlace and order[myPlace - 1], myPlace and order[myPlace + 1]
    if ca then
      local g, down = GP.interval(G.gaps, ca.index, 0)
      r.aheadName, r.aheadNo, r.ahead = short(ca.index), G.numbers[ca.index], (g and { value = g }) or (down and { lapsDown = down }) or nil
    end
    if cb then
      local g, down = GP.interval(G.gaps, 0, cb.index)
      r.behindName, r.behindNo, r.behind = short(cb.index), G.numbers[cb.index], (g and { value = g }) or (down and { lapsDown = down }) or nil
    end
  else
    r.pos = myPlace or ((me.racePosition or 0) > 0 and me.racePosition or nil)
    r.lapText = ("LAP %d"):format(me.lapCount + 1)
    r.subText = (G.kind == "qualifying" and "Qualifying · " or "Practice · ") .. fmtTime(sim.sessionTimeLeft) .. " left"
    -- physical neighbours on track (time ~ distance / my speed)
    local spd = math.max(me.speedKmh / 3.6, 10)
    local bestA, bestB
    for _, c in ac.iterateCars() do
      if c.index ~= 0 and not c.isInPitlane and not isSC(c.index) then
        local da = S.ahead(me.splinePosition, c.splinePosition, L)
        local db = S.ahead(c.splinePosition, me.splinePosition, L)
        if da < L / 2 and (not bestA or da < bestA[1]) then bestA = { da, c.index } end
        if db < L / 2 and (not bestB or db < bestB[1]) then bestB = { db, c.index } end
      end
    end
    if bestA then r.aheadName, r.aheadNo, r.ahead = short(bestA[2]), G.numbers[bestA[2]], { value = bestA[1] / spd } end
    if bestB then r.behindName, r.behindNo, r.behind = short(bestB[2]), G.numbers[bestB[2]], { value = bestB[1] / spd } end
  end
  r.last = lapTime(me.previousLapTimeMs)
  r.best = lapTime(G.kind == "race" and CX.get(me, "bestLapTimeMs", nil) or bestValid(0))
  r.no = G.numbers[0]
  v.race = r
  -- the Leaderboard window: the whole running order (Practice view; HP.leaderboard hides it in Race mode)
  do
    local rows, bestLead = {}, nil
    for k, c in ipairs(order) do
      local i, dr = c.index, G.drivers[c.index]
      local row = { id = i, pos = k, no = G.numbers[i], name = short(i), me = i == 0 }
      if c.isInPitlane then row.gap, row.pit = "PIT", true
      elseif G.kind == "race" then
        if k == 1 then row.gap = "LEADER"
        else
          local g, down = GP.interval(G.gaps, order[k - 1].index, i)
          -- (negative for a moment when AC's order and the timing disagree, as when a car stops)
          row.gap = g and (g >= 0 and ("+%.3f"):format(g) or "") or (down and ("+%d LAP%s"):format(down, down > 1 and "S" or "")) or ""
        end
      else
        local best = valid[i]
        if best then
          bestLead = bestLead or best
          row.gap = k == 1 and lapTime(best) or ("+%.3f"):format((best - bestLead) / 1000)
        else row.gap = "NO TIME" end
      end
      if dr and (dr.dsq or G.black[i]) then row.pen = "DSQ"
      elseif dr and (dr.timePenaltyS or 0) > 0 then row.pen = ("+%d s"):format(dr.timePenaltyS) end
      rows[#rows + 1] = row
    end
    local title = (sess and CX.get(sess, "name", nil) or G.kind or "session"):upper()
    v.board = { title = title, sub = r.lapText, rows = rows }
  end
  -- the start gantry (NCR App.6: the red lights come on together and go out together), until 3 s after lights out
  if G.kind == "race" and SET.get("standingStart") then
    local sv = G.startView
    if sv and not G.startDone then v.start = { board = sv.board, lights = sv.lights or "off", greenLap = sv.greenLap }
    elseif G.lightsOutAt and G.clock - G.lightsOutAt < 3 then v.start = { lights = "out" } end
  end
  -- your finish: the chequered flag with your place, for 15 s after you take it
  if G.finishedAt and G.clock - G.finishedAt < 15 and not (course or G.red) then
    v.finish = { lamps = { "chequered" }, title = r.pos and ("FINISHED · P" .. r.pos) or "FINISHED",
      line1 = r.best and ("Best lap " .. r.best) or "Return to the pit lane at reduced speed",
      line2 = "Provisional · subject to the stewards" }
  end
  -- parked, with the race over: what comes next matters more than a yellow or a Safety Car still coming in (it hid the
  -- countdown after a race that ended under the Safety Car, seen in-game 2026-12-29)
  if G.homeAt and G.meetingRecorded and G.meeting and not G.red then
    local nxt = MT.nextSession(G.meeting)
    v.globalFlag, v.flag, v.postFlag, v.lineBoard = nil, nil, nil, nil
    v.finish = RE.parked(nxt and nxt.name, G.autoAt and not G.stayHere and G.autoAt - os.time() or nil)
  end

  -- driver's record
  local tlText, severe = trackLimitsText(d, me)
  if not G.resultsAt or now - G.resultsAt > 0.5 then G.resultsCache, G.resultsAt = resultsView(), now end   -- 2 Hz
  -- the classification once your session is over (you took the flag, or the session ended), in both modes; while
  -- you're racing the Leaderboard has the live order, so the middle of the road stays clear (A2)
  local over = G.finishedAt or sim.isSessionFinished or G.reportWritten or G.meetingRecorded
  -- not over the road while you're still driving your cool-down lap
  if over and not (G.overMs and G.finishedAt and not G.homeAt) then v.results = G.resultsCache end
  v.record = { tl = d.trackLimits, tlText = tlText, tlSevere = severe, timePen = d.timePenaltyS, dsq = d.dsq or G.black[0] }
  if pend then
    v.record.stopGo = pend.kind == "stop_go"
    v.record.dtLapsLeft = math.max(0, R.serveWithinLaps - (me.lapCount - pend.notifiedLap))
  end

  -- race mode extras: flag only at the post, boards at the line, pit board once a lap
  v.postFlag = course or (blue and v.flag) or nil
  local sinceLine = G.lineT and (now - G.lineT) or 1e9
  if personal and sinceLine < 8 then v.lineBoard = personal end
  if G.kind == "race" and sinceLine < 8 then
    v.pitBoard = { l1 = "P" .. (r.pos or "-"),
      l2 = (r.ahead and r.ahead.value and ("%+.1f"):format(-r.ahead.value))
        or (r.behind and r.behind.value and ("%+.1f"):format(r.behind.value)) or nil,
      l3 = (not timed and sess.laps > 0) and ("L%d"):format(math.max(0, sess.laps - me.lapCount)) or nil }
  end
  -- Settings > Display > "Preview every signal": each one in turn, 3 s apiece, over the live view (display only;
  -- race control itself is untouched). Wording as the real signals use it.
  if previewAt then
    local PREVIEW = {
      { lamps = { "yellow" }, title = "YELLOW", line1 = "Slow down · no overtaking", line2 = "Preview · NCR App.8 1.7e", post = 4 },
      { lamps = { "yellow", "yellow" }, title = "DOUBLE YELLOW", line1 = "Slow down considerably · be ready to stop", line2 = "Preview · NCR App.8 1.7f", post = 5 },
      { lamps = { "green" }, title = "GREEN", line1 = "All clear", line2 = "Preview · NCR App.8 1.7i", post = 6 },
      { lamps = { "oil" }, title = "SLIPPERY SURFACE · WAVED", line1 = "Slippery surface imminent", line2 = "Preview · NCR App.8 1.7h", post = 7 },
      { lamps = { "blue" }, title = "BLUE FLAG · WAVED", line1 = "A faster car is trying to pass: let it by", line2 = "Preview · NCR App.8 1.7c" },
      { lamps = { "yellow", "sc" }, title = "SAFETY CAR", line1 = "No overtaking · close up behind the Safety Car", line2 = "Preview · NCR App.8 Art.2" },
      { lamps = { "purple" }, title = "CODE 60", line1 = "60 km/h · no overtaking", line2 = "Preview · NCR App.8 Art.3" },
      { lamps = { "red" }, title = "RED FLAG", line1 = "Slow down · no overtaking · return to the grid", line2 = "Preview · NCR App.8 1.7j" },
      { lamps = { "bw", "number" }, number = G.numbers[0] or "?", title = "BLACK / WHITE", line1 = "Driving conduct warning", line2 = "Preview · NCR App.8 1.7l" },
      { lamps = { "mechanical", "number" }, number = G.numbers[0] or "?", title = "MECHANICAL", line1 = "Pit next lap for repairs", line2 = "Preview · NCR App.8 1.7k" },
      { lamps = { "black" }, number = G.numbers[0] or "?", title = "BLACK FLAG", line1 = "Pit next lap · report to the Clerk", line2 = "Preview · NCR App.8 1.7m" },
      { lamps = { "chequered" }, title = "FINISHED · P1", line1 = "Best lap 1:15.118", line2 = "Preview · provisional" },
      { start = { board = "1 MIN" } }, { start = { board = "30 SEC" } }, { start = { board = "5 SEC" } },
      { start = { lights = "red" } }, { start = { lights = "out" } },
    }
    local k = math.floor((now - previewAt) / 3) + 1
    if k > #PREVIEW then previewAt = nil
    else
      local p = PREVIEW[k]
      if p.start then v.start = { board = p.start.board, lights = p.start.lights or "off" }; v.flag, v.postFlag, v.finish = nil, nil, nil
      else v.flag, v.postFlag, v.finish, v.lineBoard = p, p, nil, nil end
      v.ticker = { text = ("Signal preview %d of %d"):format(k, #PREVIEW), age = (now - previewAt) % 3 }
    end
  end
  return v
end

-- HUD windows: each panel is its own CSP app window (manifest WINDOW_2..7), so the driver can move
-- it, hide it from the app bar and keep it clear of their other apps. The view is built once per
-- frame and shared.
local arrange = false            -- show every panel with sample content, to place them (not saved)
local panelState = {}   -- per HUD panel: shown last frame, its last view (for the fade-out)
local function hudWindow(draw)
  if not G or not G.kind or sim.isOnlineRace or sim.isReplayActive or not ac.getCar(0) then return end
  local ok, err = pcall(function()
    if viewSession ~= G then
      viewSession, viewCache, panelState = G, nil, {}
      HC.resetMotion()
      HP.resetMotion()
    end
    if viewAt ~= G.clock or not viewCache or viewCache.mode ~= SET.get("hudMode") then
      viewCache, viewAt = buildView(), G.clock
    end
    HC.ctx, HC.oy, HC.alpha = viewCache, 0, 1
    -- the UI clock for animations (display only); the session clock where ui.time is missing
    -- a clock that keeps running while the sim is paused (AC's setup screen before Drive): the session clock stops
    -- there, which froze a message's animation at its first frame (an empty "RACE CONTROL" box, seen 2026-12-13)
    local okT, uiT = pcall(function() return ui.time() end)
    if not (okT and type(uiT) == "number") then okT, uiT = pcall(function() return os.preciseClock() end) end
    HC.now = (okT and type(uiT) == "number") and uiT or G.clock
    HC.motion = not SET.get("reduceMotion")
    -- Never fade or replay stale instructions. Messages own their opening and closing.
    local instant = draw == HP.flags or draw == HP.start or draw == HP.messages or draw == HP.record
    local st = panelState[draw] or {}
    panelState[draw] = st
    if not st.shown then st.inAt = HC.now end
    HC.alpha = (instant or not HC.motion) and 1 or HC.prog(HC.now - (st.inAt or HC.now), 0.25)
    local w, h = draw(viewCache, arrange)
    if w then
      st.shown, st.view, st.goneAt, st.arranged = true, viewCache, nil, arrange
    elseif not instant and st.shown and st.view and HC.motion and st.view.mode == viewCache.mode and not st.arranged then
      st.goneAt = st.goneAt or HC.now
      local fade = 1 - HC.prog(HC.now - st.goneAt, 0.3)
      if fade > 0 then
        HC.alpha, HC.oy = fade, 0
        w, h = draw(st.view, arrange)
      end
      if fade <= 0 or not w then st.shown, st.view, st.goneAt = false, nil, nil end
    else
      st.shown = false
    end
    if w then
      if arrange then h = A2.arrangeTag(h, viewCache.scale) end
      ui.dummy(vec2(w, h + HC.oy))
    end
    HC.oy, HC.alpha = 0, 1
  end)
  if not ok then
    HC.oy, HC.alpha = 0, 1
    G.hudErr = tostring(err)
    if not G.hudErrLogged then G.hudErrLogged = true; ac.log("BRSCC RC HUD error: " .. G.hudErr) end
  end
end
-- Place new windows and explicit resets only. CSP retains individual placements.
applyLayout = function(force, show)
  local ui_ = 1
  pcall(function() ui_ = ac.getUI().uiScale or 1 end)
  if ui_ <= 0 then ui_ = 1 end
  local W, H = CX.get(sim, "windowWidth", 1920) / ui_, CX.get(sim, "windowHeight", 1080) / ui_
  local LAYOUT = A2.layout(W,H,SET.get("hudScale"))
  local ours = {}
  for _, win in ipairs(ac.getAppWindows() or {}) do if LAYOUT[win.title] then ours[#ours + 1] = win end end
  -- untouched = every panel still stacked where CSP spawned them; a layout the driver made is left alone
  if not force then
    for _, win in ipairs(ours) do
      local a, b = win.position, ours[1].position
      if a and b and (math.abs(a.x - b.x) > 2 or math.abs(a.y - b.y) > 2) then return #ours end
    end
  end
  for _, win in ipairs(ours) do
    local spot, acc = LAYOUT[win.title], ac.accessAppWindow(win.name)
    if acc and acc:valid() then
      acc:move(vec2(spot[1],spot[2]))
      -- the button also opens every BRSCC panel (each hides itself when it has nothing to show, and Race mode
      -- keeps Timing and the Leaderboard hidden), so one click gives the whole HUD
      if show and acc.setVisible then pcall(function() acc:setVisible(true) end) end
    end
  end
  return #ours
end

-- "Show everything" (Settings > Display): every BRSCC window open, sample content in every panel, our HUD panels in
-- their A2 spots and every other open app window (Kunos, Python, CSP apps) packed tidily round them, the road clear.
-- Nothing is closed. The pack waits a moment so the newly opened windows have sized themselves to their content.
local CONTROL_WINDOWS = { "BRSCC Race Control - Settings", "BRSCC Race Control", "BRSCC Clerk of the Course", "BRSCC Championship" }
local packAt
local function uiNow()
  local ok, t = pcall(function() return ui.time() end)
  if ok and type(t) == "number" then return t end
  return os.preciseClock and os.preciseClock() or os.clock()
end
local function showEverything()
  arrange = true
  SET.set("developer", true)
  applyLayout(true, true)
  for _, win in ipairs(ac.getAppWindows() or {}) do
    for _, t in ipairs(CONTROL_WINDOWS) do
      if win.title == t then
        local acc = ac.accessAppWindow(win.name)
        if acc and acc:valid() and acc.setVisible then pcall(function() acc:setVisible(true) end) end
      end
    end
  end
  packAt = uiNow() + 0.6
end
local function packEverything()
  local ui_ = 1
  pcall(function() ui_ = ac.getUI().uiScale or 1 end)
  if ui_ <= 0 then ui_ = 1 end
  local W, H = CX.get(sim, "windowWidth", 1920) / ui_, CX.get(sim, "windowHeight", 1080) / ui_
  local LAYOUT = A2.layout(W, H, SET.get("hudScale"))
  local fixed, others, names = {}, {}, {}
  for _, win in ipairs(ac.getAppWindows() or {}) do
    local sz = win.size
    if win.visible and sz and sz.x > 1 and sz.y > 1 then
      local w, h = sz.x / ui_, sz.y / ui_
      local spot = LAYOUT[win.title]
      if spot then fixed[#fixed + 1] = { name = win.name, x = spot[1], y = spot[2], w = w, h = h }
      else
        local menu = false
        for _, t in ipairs(CONTROL_WINDOWS) do if win.title == t then menu = true end end
        others[#others + 1] = { name = win.name, w = w, h = h, zone = menu and "centre" or nil }
        names[win.name] = win.title
      end
    end
  end
  local pos, crowded = WPK.pack(others, fixed, W, H)
  local moved = 0
  for name, p in pairs(pos) do
    local acc = ac.accessAppWindow(name)
    if acc and acc:valid() then acc:move(vec2(p[1], p[2])); moved = moved + 1 end
  end
  local msg = ("Show everything: %d BRSCC panels in place, %d other windows arranged"):format(#fixed, moved)
  if #crowded > 0 then msg = msg .. (" (%d couldn't fit without overlapping)"):format(#crowded) end
  ac.log("BRSCC RC: " .. msg)
  return msg
end
local packNote

function script.rcWinFlags() hudWindow(HP.flags) end
function script.rcWinStrip() hudWindow(HP.strip) end
function script.rcWinMessages() panelOpenT = 1; hudWindow(HP.messages) end
function script.rcWinTiming() hudWindow(HP.timing) end
function script.rcWinRecord() hudWindow(HP.record) end
function script.rcWinPitBoard() hudWindow(HP.pitBoard) end
function script.rcWinResults() hudWindow(HP.results) end
function script.rcWinStart() hudWindow(HP.start) end
function script.rcWinLeaderboard() hudWindow(HP.leaderboard) end

-- Settings window ---------------------------------------------------------------------------
local function radio(label, key, value)
  if ui.radioButton(label, SET.get(key) == value) then SET.set(key, value) end
end
local function slider(label, key, min, max, fmt, int)
  local v, changed = ui.slider(label, SET.get(key), min, max, fmt, int)
  if changed then SET.set(key, v) end
end
local function check(label, key)
  if ui.checkbox(label, SET.get(key)) then SET.set(key, not SET.get(key)) end
end

script.rcSettings = A2.window("Settings", VERSION, function(dt)
  if sim.isOnlineRace then ui.text("BRSCC Race Control is offline-only."); return end
  if ui.checkbox("Enable Race Control for offline sessions", SET.get("raceControl")) then
    SET.set("raceControl", not SET.get("raceControl"))
  end
  if G and (G.off and true or false) == SET.get("raceControl") then
    ui.textColored(SET.get("raceControl") and "Comes on at the next session start." or "Goes off at the next session start.",
      rgbm(1, 0.8, 0.2, 1))
    ui.sameLine()
    if ui.button("Restart session now") then ac.tryToRestartSession() end
  end
  if G and G.off then return end
  if G and G.hudErr then ui.textColored("HUD error: " .. G.hudErr, rgbm(1, 0.3, 0.3, 1)) end
  for n = 1, math.min(3, #CX.errorOrder) do
    local k = CX.errorOrder[n]
    ui.textColored(("Script error (x%d): %s"):format(CX.errors[k], k), rgbm(1, 0.3, 0.3, 1))
  end
  ui.tabBar("rcTabs", nil, function()
    ui.tabItem("Display", nil, function()
      A2.section("What you see while driving")
      radio("Practice: timing, gaps, flags and messages", "hudMode", "practice")
      radio("Race: only what a real driver gets, the flags, the line boards and your pit board", "hudMode", "race")
      A2.section("Panels")
      local previousScale = SET.get("hudScale")
      slider("Size", "hudScale", 0.6, 1.5, "%.2f")
      if previousScale ~= SET.get("hudScale") then viewCache = nil end
      if ui.button("Put every panel in its place") then
        viewCache = nil
        CX.guard("layout", applyLayout, true, true)
      end
      ui.textWrapped("Opens all the BRSCC panels and lays them out. To make your own layout, drag any panel where you want it; " ..
        "it stays there. Turn single panels on or off in the app bar on the right of the screen.")
      if ui.checkbox("Show sample content in every panel, while I move them", arrange) then arrange = not arrange end
      if ui.button(previewAt and "Showing every flag and board..." or "Show me every flag and board (about 50 seconds)") then
        previewAt = G and G.clock or 0
      end
      if packAt and uiNow() >= packAt then packAt = nil; CX.guard("packAll", function() packNote = packEverything() end) end
      check("Less movement: flags, boards and numbers change at once", "reduceMotion")
      A2.section("Sound")
      check("A chime with each message to me", "sounds")
      A2.section("Between sessions")
      check("Go straight to the car when the next session loads", "autoStart")
      A2.section("Developer")
      if ui.checkbox("Developer mode: let the AI drive my car, stage incidents, tune the AI", SET.get("developer")) then
        SET.set("developer", not SET.get("developer"))
        if not SET.get("developer") and testDriver then testDriver = false; SET.set("testDriver", false) end   -- never left on, hidden
      end
      if SET.get("developer") then
        if ui.button("Show everything: open every window and arrange all apps") then CX.guard("showAll", showEverything) end
        ui.textWrapped(packNote or "Opens every BRSCC window with sample content and arranges all the other open apps round them. Nothing is closed.")
      end
    end)
    ui.tabItem("Rules", nil, function()
      A2.section("After the chequered flag")
      check("Drive a cool-down lap back to the pits (REGS 2.8)", "coolDownLap")
      ui.textWrapped("While this is on, the time on Assetto Corsa's own apps runs 15 minutes long in races. Ours is right. " ..
        "Applies from the next race.")
      A2.section("Championship trophies (REGS 1.4.1): set these before a season starts")
      check("Masters Trophy: I'm 45 or over by the end of the season", "playerMasters")
      check("Rookie Trophy: fewer than 4 circuit races since my first race licence", "playerRookie")
      A2.section("When a car is stopped on the track")
      radio("Safety Car (REGS 2.12, NCR App.8 Art.2): every BRSCC event", "neutralisation", "sc")
      radio("Code 60 (NCR App.8 Art.3): only if the event names it", "neutralisation", "code60")
      radio("Full Course Yellow (NCR App.8 Art.4): only if the event names it; escalates to the SC", "neutralisation", "fcy")
      ui.textWrapped("Select before starting a meeting. Code 60 meetings omit the physical Safety Car.")
      A2.section("Safety Car")
      radio("Automatic: the XF Sportbrake if installed, otherwise the BMW 1M", "scCarModel", "auto")
      for _, c in ipairs(SCC.CARS) do radio(c.name, "scCarModel", c.model) end
      ui.textWrapped("A car that isn't installed falls back to the BMW 1M, so there's always a Safety Car. Applies from the next relaunch.")
      A2.section("Track limits (NCR Ch.12 App.7 1.6 / 1.11)")
      slider("Wheels beyond the kerb for a breach", "trackLimitWheels", 1, 4, "%.0f", true)
      ui.textWrapped("NCR: any part of any tyre beyond the kerb's outer edge = 1. Kerbs never count.")
      slider("Minimum excursion (s)", "trackLimitMinS", 0.1, 1.0, "%.2f")
      ui.text("Where a circuit's own racing line runs wide:")
      radio("By situation: allowed only where the field regularly goes, and only that far out", "trackLimitMode", "situation")
      radio("Lenient: once three cars have run wide somewhere, it's allowed there for good", "trackLimitMode", "lenient")
      radio("Strict: never allowed", "trackLimitMode", "strict")
      A2.section("Fixed by the regulations (not adjustable)")
      ui.textWrapped(("Pit limit %d km/h · drive-through within %d laps · track-limits ladder: noted, " ..
        "warning, +5 s, +10 s, drive-through, black flag · lights out 2-7 s after red."):format(R.pitLimitKmh, R.serveWithinLaps))
    end)
    if not SET.get("developer") then return end
    ui.tabItem("Testing", nil, function()
      if G.scIndex and ac.focusCar and ui.button("Camera on the Safety Car") then CX.guard("focusSC", ac.focusCar, G.scIndex) end
      if ac.focusCar and ui.button("Camera back on my car") then CX.guard("focusMe", ac.focusCar, 0) end
      if ui.checkbox("Test driver: the AI drives my car (laps invalid; remembered until you untick it)", testDriver) then
        testDriver = not testDriver
        SET.set("testDriver", testDriver)
      end
      ui.textWrapped("For automated in-game testing. Race control still judges the car exactly as it judges you.")
      slider("Test meeting races: test driver's grid slot (0 = where it qualified)", "testDriverGrid", 0, 10, "%.0f", true)
      if physics.setAILevel then
        slider("Test driver pace (AI level, 1 = AC's 100%)", "testDriverPace", 0.8, 1, "%.2f")
        slider("The rest of the field's pace while the test driver is on", "testFieldPace", 0.7, 1, "%.2f")
      end
      local miss = CX.missingList()
      if #miss > 0 then ui.text("CSP " .. CX.cspVersion() .. ": fields not in this version (handled): " .. table.concat(miss, ", ")) end
      A2.section("Test scenarios")
      ui.textWrapped("Make the incidents a clean race never has. Race control judges what happens like any " ..
        "other incident. Races only; AI cars near mid-field are chosen. Any scenario voids the session.")
      testScenarios()
    end)
    ui.tabItem("AI", nil, function()
      check("Pit guard: in races AI pit only when race control sends them", "aiPitGuard")
      A2.section("Yellow-flag behaviour")
      slider("Single yellow: share of entry speed", "aiSingleFactor", 0.6, 1.0, "%.2f")
      slider("Double yellow: max km/h", "aiDoubleMaxKmh", 50, 140, "%.0f")
    end)
    ui.tabItem("Marshal posts", nil, function()
      if not G then ui.text("Waiting for session..."); return end
      ui.text(("%s: %d posts (%s)"):format(G.trackId, #G.map, G.mapSource or "?"))
      radio("Automatic (recorded map if there is one, else from track geometry)", "postsSource", "auto")
      radio("Evenly spaced (12)", "postsSource", "even")
      if ui.button("Rebuild posts now") then
        local map, _, src = loadMap()
        G.map, G.mapSource, G.flags = map, src, F.new(map)
        say(("Marshal posts rebuilt: %d (%s)"):format(#map, src))
      end
      A2.section("Record the real posts (overrides automatic)")
      G.edit = G.edit or { posts = {}, name = "" }
      local me = ac.getCar(0)
      if me then
        local newName = ui.inputText("Post name (e.g. Post 3 / Copse)", G.edit.name)
        if newName then G.edit.name = newName end
        if ui.button("Mark post at my car") then
          local nm = (G.edit.name ~= "" and G.edit.name) or ("Post " .. (#G.edit.posts + 1))
          G.edit.posts[#G.edit.posts + 1] = { from = math.floor(me.splinePosition * 10000) / 10000, name = nm }
          G.edit.name = ""
        end
        ui.sameLine()
        if ui.button("Undo") then table.remove(G.edit.posts) end
        ui.sameLine()
        if ui.button("Save map") and #G.edit.posts >= 3 then
          local dir = ac.getFolder(ac.FolderID.ScriptOrigin) .. "/data/tracks"
          io.createDir(dir)
          io.save(dir .. "/" .. G.trackId .. ".json", JSON.stringify({ track = G.trackId, sectors = G.edit.posts }))
          G.map, G.mapSource = S.normalise(G.edit.posts), "recorded map"
          G.flags = F.new(G.map)
          say(("Marshal map saved: %d posts for %s"):format(#G.map, G.trackId), true)
        end
        ui.text(("%d marked · you are at %.4f (need 3+)"):format(#G.edit.posts, me.splinePosition))
      end
      A2.section("Current posts")
      for k, sct in ipairs(G.map) do
        local l = G.flags.level[k]
        local txt = ("%2d  %5.0f m  %s  %s"):format(k, sct.from * sim.trackLengthM, sct.name,
          l == 2 and "DOUBLE YELLOW" or l == 1 and "YELLOW" or "")
        if l > 0 then ui.textColored(txt, rgbm(1, 0.85, 0, 1)) else ui.text(txt) end
      end
    end)
  end)
end)

-- Test scenarios (Settings > Testing; testscn.lua) ------------------------------------------------
local V3 = vec3 or function(x, y, z) return { x = x, y = y, z = z } end
local function v3(t) return V3(t.x, t.y, t.z) end
local function tv(p) return { x = p.x, y = p.y, z = p.z } end

-- A scenario's stopped car: brought to a halt with a gentle stop, then (AI-driven, the test driver too)
-- held on AC's braking counter, which AC's own recovery leaves alone (a gentle-stopped car gets swept
-- into its box after ~20 s: seen in-game).
local function scnHold(i)
  physics.setGentleStop(i, true)
  G.scn.stopped[i] = { phase = "braking" }
  -- pull over to the nearer edge while slowing, like a driver with a problem (on the racing line the field
  -- stopped behind it, seen in-game); still on the tarmac, so it stays a car stopped ON track
  if physics.setAISplineOffset and ac.worldCoordinateToTrack then
    CX.guard("scnPullOver", function()
      local tc = ac.worldCoordinateToTrack(ac.getCar(i).position)
      physics.setAISplineOffset(i, ((tc.x or 0) < 0 and -1 or 1) * TS.edgeLat, true)
    end)
  end
end
scnRelease = function(i)
  if physics.setAISplineOffset then CX.guard("scnPullOver", physics.setAISplineOffset, i, 0, false) end
  physics.setGentleStop(i, false); AI.hold(i, false)
  if G.scn then G.scn.stopped[i] = nil end
end

local function scnCars()
  local out = {}
  for i = 0, sim.carsCount - 1 do
    local c = ac.getCar(i)
    if c then
      out[#out + 1] = { i = i, ai = c.isAIControlled and i ~= 0, sc = isSC(i), inPit = c.isInPitlane,
        speedKmh = c.speedKmh, pos = c.racePosition }
    end
  end
  return out
end

scnNote = function(text)
  ac.log("BRSCC RC test scenario: " .. text)
  G.scn.log[#G.scn.log + 1] = text
end

local function scnContact(kind)
  local att, tgt = TS.pickPair(G.scn, scnCars(), 60)
  if not att then scnNote("no pair of AI cars running together for a " .. kind .. " contact"); return end
  local c = ac.getCar(tgt)
  local pos, dir, vel = TS.place(kind, { pos = tv(c.position), vel = tv(c.velocity), look = tv(c.look), side = tv(c.side) })
  physics.setCarPosition(att, v3(pos), V3(-dir.x, -dir.y, -dir.z))        -- AC takes the direction of the tail
  physics.setCarVelocity(att, v3(vel))
  scnNote(("%s contact: %s onto %s"):format(kind, name(att), name(tgt)))
end

testScenarios = function()
  if not G or G.kind ~= "race" then ui.text("Start a race to use these."); return end
  G.scn = G.scn or TS.new()
  -- a scenario makes an incident that didn't happen: like a Clerk call, it voids the session
  local function btn(label, fn, noVoid)
    if ui.button(label) then
      if not noVoid then clerkAct("test scenario: " .. label) end
      CX.guard("scenario", fn)
    end
  end
  btn("Stop a car on track (yellows, Safety Car)", function()
    local i = TS.pick(G.scn, scnCars(), 1, 40)[1]
    if not i then return scnNote("no AI car running") end
    scnHold(i)
    scnNote(name(i) .. " stopped on track")
  end)
  btn(("Stop %d cars (automatic red flag)"):format(R.redFlag.autoStoppedCars), function()
    for _, i in ipairs(TS.pick(G.scn, scnCars(), R.redFlag.autoStoppedCars, 40)) do
      scnHold(i)
      scnNote(name(i) .. " stopped on track")
    end
  end)
  btn(("Slow car, %d km/h (blue flags)"):format(TS.slowKmh), function()
    local i = TS.pick(G.scn, scnCars(), 1, 0)[1]
    if not i then return scnNote("no AI car") end
    G.scn.slow[i] = true
    scnNote(name(i) .. " slowed to " .. TS.slowKmh .. " km/h")
  end)
  btn("Send a car into the pits (pit-lane speed)", function()
    local i = TS.pick(G.scn, scnCars(), 1, 0)[1]
    if not i then return scnNote("no AI car") end
    G.scn.pit[i] = true; AI.requestPit(i)
    scnNote(name(i) .. " sent into the pits (AC's AI may keep to the limiter itself)")
  end)
  btn("Rear contact", function() scnContact("rear") end)
  btn("Side contact", function() scnContact("side") end)
  btn("Stop my car on track (Safety Car, AI behind it)", function()
    scnHold(0)
    G.scn.recover = { i = 0, t = 0 }
    scnNote(name(0) .. " stopped on track; released " .. TS.recoverAfterS .. " s after the Safety Car is out")
  end)
  btn("Clear scenarios", function()
    for i in pairs(G.scn.stopped) do scnRelease(i) end
    G.scn.stopped, G.scn.slow, G.scn.pit = {}, {}, {}
    scnNote("cleared: stopped cars released, slow car back to race pace")
  end, true)
  for n = #G.scn.log, math.max(1, #G.scn.log - 5), -1 do ui.text(G.scn.log[n]) end
end

-- Race Control panel: the Clerk of the Course's own calls, for testing and overriding. Each one goes
-- through exactly the code an automatic trigger uses. Any of them voids the session: race control
-- intervened with no incident, so the result can't count (no points, no penalty points, no warnings).
clerkAct = function(what)
  if not G.voided then
    G.voided = what
    say("RACE CONTROL TEST (" .. what .. ") - this session's results will not count", true, true)
  end
end
clerkPanel = function()
  A2.section("Race Control panel")
  if G.voided then
    ui.textColored("This session is VOID: " .. G.voided, rgbm(1, 0.62, 0.1, 1))
  else
    ui.textWrapped("Any call here voids this session: no points, penalty points or warnings count from it.")
  end
  if G.kind ~= "race" then
    -- practice / qualifying: only the red flag (REGS 2.6.1: back to the pit lane)
    local redOut = SR.isRed(G.sred)
    if ui.button(redOut and "Red flag (out)" or "Red flag") and not redOut then
      clerkAct("red flag by the Clerk"); G.redRequest = "stopped by the Clerk of the Course"
    end
    return
  end
  -- the buttons always sit in the same place (seen in-game: a shifting button got the wrong click); one that
  -- doesn't apply right now says so and does nothing
  local scOn = SET.get("neutralisation") == "sc" and G.scIndex ~= nil
  local scOut = G.scState and NT.scActive(G.scState)
  local canDeploy = scOn and not G.scOut and not scOut and not G.red
    and (not SET.get("standingStart") or G.startDone) and next(G.finished) == nil
  local canIn = scOut and G.scOut and G.scState.phase == "deployed"
  if ui.button(canDeploy and "Deploy the Safety Car" or "Deploy the Safety Car (n/a)") and canDeploy then
    clerkAct("Safety Car deployed by the Clerk"); G.clerkSC = "deploy"
  end
  ui.sameLine()
  if ui.button(canIn and "Safety Car in this lap" or "Safety Car in this lap (n/a)") and canIn then
    clerkAct("Safety Car called in by the Clerk"); G.clerkSC = "in"
  end
  local redOut = G.red or SR.isRed(G.sred)
  if ui.button(redOut and "Red flag (out)" or "Red flag") and not redOut then
    clerkAct("red flag by the Clerk"); G.redRequest = "stopped by the Clerk of the Course"
  end
  -- Code 60 / FCY, when the event uses one (Settings > Rules)
  local neut = SET.get("neutralisation")
  local nLabel = neut == "code60" and "Code 60" or (neut == "fcy" and "Full Course Yellow" or nil)
  local canN = nLabel and not G.scRestricted and not G.red and (not G.nst or G.nst.phase == "none") and next(G.finished) == nil
  ui.sameLine()
  if ui.button(canN and nLabel or ((nLabel or "Code 60 / FCY") .. " (n/a)")) and canN then
    clerkAct(nLabel .. " by the Clerk"); G.clerkNeutral = true
  end
  if scOn and not G.scParked and not scOut then
    ui.textWrapped("Safety Car on its way to the pit lane: deploying now puts the boards out at once, and it joins as soon as it's ready.")
  elseif not scOn then ui.textWrapped("Safety Car unavailable in this mode or missing from the grid.") end
end

-- Race Control window: stewards' ledger + log ----------------------------------------------------
-- Meeting controls in the Race Control window: start one, continue between sessions, standings.
local meetQualiMin, meetRaceMin = 20, 20   -- BRSCC series format (R.championship); a one-off may change them
-- Championship standings (REGS 1.6-1.7): overall, Masters and Rookie
local function championshipUI()
  local s = loadSeason()
  if not s or not next(s.rounds) then return end
  local held = 0
  for _ in pairs(s.rounds) do held = held + 1 end
  A2.section(("2026 championship - after %d round%s"):format(held, held == 1 and "" or "s"))
  local final = SN.finished(s)
  for k, r in ipairs(SN.standings(s)) do
    if k > 12 then break end
    ui.text(("%2d  %-24s %4d pts  (net %d)%s%s"):format(k, r.name, final and r.total or r.gross, r.total,
      r.masters and "  M" or "", r.rookie and "  R" or ""))
  end
  ui.textColored("Full standings, round by round and each driver's record: the BRSCC Championship window (app bar).",
    rgbm(0.68, 0.71, 0.77, 1))
  local function leader(kind, label)
    local t = SN.trophy(s, kind)
    if t[1] then ui.text(("%s: %s, %d pts"):format(label, t[1].name, t[1].total)) end
  end
  leader("masters", "Masters Trophy (REGS 1.7.3)")
  leader("rookie", "Rookie Trophy (REGS 1.7.3)")
  local ex = SN.excluded(s)
  if #ex > 0 then ui.textWrapped("Not eligible for the next event: " .. table.concat(ex, ", ")) end
end

-- ── the Championship window (BRSCC Championship): standings, round by round, each driver's record, trophies ──
local champ = { s = nil, at = -1e9, sel = nil }
local function champSeason()
  if os.time() - champ.at >= 2 then champ.s, champ.at = loadSeason(), os.time() end   -- the file, every 2 s at most
  return champ.s
end
local MUTE, ME = HC.C.mute, HC.C.white
local function isMe(s, name)
  for _, e in ipairs(s.entries) do if e.name == name then return e.isPlayer end end
  return false
end
-- a simple table: heads = { {"Pos", 40}, ... }; rows = { { cells..., me = bool }, ... }
local function champTable(id, heads, rows, onClick)
  ui.columns(#heads, false, id)
  for k, h in ipairs(heads) do ui.setColumnWidth(k - 1, h[2]) end
  for _, h in ipairs(heads) do ui.textColored(h[1], MUTE); ui.nextColumn() end
  for i, row in ipairs(rows) do
    for k = 1, #heads do
      local cell = tostring(row[k] or "")
      if k == 2 and onClick then
        if ui.selectable(cell .. "##" .. id .. i, champ.sel == row[2]) then onClick(row) end
      elseif row.me then ui.textColored(cell, ME)
      elseif row.mute and row.mute[k] then ui.textColored(cell, MUTE)
      else ui.text(cell) end
      ui.nextColumn()
    end
  end
  ui.columns(1)
end

local function champStandings(s, rows, final)
  local hist = SN.history(s)
  local held = hist.rounds
  local prevR = held[#held - 1]
  local netShown = #held > R.points.dropLowest      -- with 3 rounds or fewer every round would be "dropped"
  local out = {}
  for k, r in ipairs(rows) do
    local was = prevR and hist.pos[r.name] and hist.pos[r.name][prevR]
    local wins = r.allPlaces and r.allPlaces[1] or 0
    out[#out + 1] = { pos = k, name = r.name, tags = (r.masters and "MASTERS " or "") .. (r.rookie and "ROOKIE" or ""),
      points = final and r.total or r.gross, net = final and r.gross or (netShown and r.total or "-"),
      pp = r.penaltyPoints > 0 and r.penaltyPoints or "", wins = wins > 0 and wins or "",
      move = was and (was - k) or 0, me = isMe(s, r.name) }
  end
  -- drawn with the HUD's kit, so the window matches the panels on track
  local okC, cur = pcall(ui.getCursor)
  if not (okC and cur and cur.y) then cur = vec2(0, 0) end
  HC.ctx, HC.alpha, HC.motion = { scale = 1 }, 1, false
  local okW, avail = pcall(ui.availableSpaceX)
  local w, h = HP.standings(out, { "POS", "DRIVER", final and "NET" or "POINTS", final and "GROSS" or "NET", "PEN PTS", "WINS", "MOVE" },
    1, cur.y, okW and avail or 600)
  ui.dummy(vec2(w, h))
  ui.textWrapped(final and "Final standings: best rounds less the 3 lowest (REGS 1.6.2), penalty points x3 off (REGS 4.2.4)."
    or "During the season: points less penalty points x3 (REGS 4.2.4); Net = with the 3 lowest dropped (REGS 1.6.2), " ..
    "the final score (ranking OURS). Masters and Rookie: REGS 1.4.1.")
end

local function champRounds(s)
  local hist = SN.history(s)
  ui.textColored("Finishing place in each round (dropped rounds in grey), then the championship position after each round.", MUTE)
  local heads = { { "Driver", 170 } }
  for _, r in ipairs(hist.rounds) do heads[#heads + 1] = { "R" .. r, 38 } end
  local rows, posRows = {}, {}
  for _, st in ipairs(SN.standings(s)) do
    local rec = SN.record(s, st.name)
    local me = isMe(s, st.name)
    local row, prow = { st.name, me = me, mute = {} }, { st.name, me = me }
    for k, rd in ipairs(rec.rounds) do
      row[k + 1] = rd.place
      if rd.dropped then row.mute[k + 1] = true end
      prow[k + 1] = hist.pos[st.name] and hist.pos[st.name][rd.round] or ""
    end
    rows[#rows + 1], posRows[#posRows + 1] = row, prow
  end
  local hScroll = type(ui.WindowFlags) == "table" and ui.WindowFlags.HorizontalScrollbar or 0
  ui.childWindow("champRoundsScroll", vec2(0, 0), false, hScroll, function()
    champTable("champRes", heads, rows)
    ui.separator()
    ui.textColored("Championship position after each round", MUTE)
    champTable("champPos", heads, posRows)
  end)
end

local function champDriver(s)
  local names = {}
  for _, r in ipairs(SN.standings(s)) do names[#names + 1] = r.name end
  if not champ.sel then for _, e in ipairs(s.entries) do if e.isPlayer then champ.sel = e.name end end end
  champ.sel = champ.sel or names[1]
  ui.combo("##champDriver", champ.sel or "", 0, function()
    for _, n in ipairs(names) do if ui.selectable(n, n == champ.sel) then champ.sel = n end end
  end)
  local rec = champ.sel and SN.record(s, champ.sel)
  if not rec then return end
  ui.text(("P%d in the championship · %d points (net %d) · %d win%s · %d podium%s · best finish %s"):format(rec.position,
    SN.finished(s) and rec.total or (rec.raw - R.points.penaltyPointMultiplier * rec.penaltyPoints), rec.total,
    rec.wins, rec.wins == 1 and "" or "s", rec.podiums, rec.podiums == 1 and "" or "s", rec.bestPlace and ("P" .. rec.bestPlace) or "-"))
  local tags = {}
  if rec.masters then tags[#tags + 1] = "Masters Trophy" end
  if rec.rookie then tags[#tags + 1] = "Rookie Trophy" end
  if #tags > 0 then ui.textColored("Eligible: " .. table.concat(tags, ", ") .. " (REGS 1.4.1)", MUTE) end
  ui.text(("Penalty points: %d of %d (NCR Ch.2 App.12)"):format(rec.penaltyPoints, R.penaltyPointReferral))
  if rec.excluded then ui.textColored("Not eligible for the next event (penalty points or a Red Warning)", rgbm(0.95, 0.3, 0.25, 1)) end
  for _, w in ipairs(rec.warnings) do
    ui.textColored(("%s Warning - %s: %s"):format(w.warning == "red" and "Red" or "Yellow", w.eventName or ("event " .. w.event), w.reason),
      w.warning == "red" and rgbm(0.95, 0.3, 0.25, 1) or rgbm(1, 0.62, 0.1, 1))
  end
  ui.separator()
  local rows = {}
  for _, rd in ipairs(rec.rounds) do
    rows[#rows + 1] = { "R" .. rd.round, rd.eventName or "", rd.place, rd.points, rd.dropped and "dropped" or "",
      mute = rd.dropped and { true, true, true, true, true } or nil }
  end
  champTable("champRec", { { "Round", 54 }, { "Event", 210 }, { "Place", 54 }, { "Points", 56 }, { "", 70 } }, rows)
end

local function champTrophies(s)
  for _, t in ipairs({ { "masters", "Masters Trophy (45 or over, REGS 1.4.1 / 1.7.3)" }, { "rookie", "Rookie Trophy (REGS 1.4.1 / 1.7.3)" } }) do
    A2.section(t[2])
    local rows = {}
    for k, r in ipairs(SN.trophy(s, t[1])) do
      rows[#rows + 1] = { k, r.name, SN.finished(s) and r.total or r.gross, me = isMe(s, r.name) }
    end
    if #rows == 0 then ui.textColored("No eligible drivers in this field.", MUTE)
    else champTable("champT" .. t[1], { { "Pos", 40 }, { "Driver", 220 }, { "Points", 70 } }, rows) end
  end
end

script.rcChampionship = A2.window("Championship", VERSION, function(dt)
  if sim.isOnlineRace then ui.text("BRSCC Race Control is offline-only."); return end
  local s = champSeason()
  if not s then
    ui.textWrapped("No season running. To start one, load any race with the drivers you want to race all year, then press " ..
      "\"Start the 2026 season\" in the BRSCC Race Control window. Standings, rounds and penalty points appear here.")
    return
  end
  if ui.button("Open the championship page") then
    writeChampPage(s)
    os.openURL("file:///" .. champPageFile():gsub("\\", "/"))
  end

  local held = #SN.held(s)
  local ev = SN.currentEvent(s)
  ui.textWrapped(("2026 BRSCC Mazda MX-5 Championship · %d of 20 rounds%s"):format(held,
    ev and (" · next: " .. ev.name .. " (" .. ev.date .. ")") or " · season complete"))
  local ex = SN.excluded(s)
  if #ex > 0 then ui.textColored("Not eligible for the next event: " .. table.concat(ex, ", "), rgbm(0.95, 0.3, 0.25, 1)) end
  -- undo the last change to the season (two clicks: it replaces the current file)
  if ui.button(champ.confirmRestore and "Click again: restore the previous save" or "Restore the previous save") then
    if champ.confirmRestore then
      champ.restoreMsg = restoreSeason() and "Restored the previous save." or "No earlier save to restore."
      champ.confirmRestore, champ.at = false, -1e9
    else champ.confirmRestore = true end
  end
  if champ.restoreMsg then ui.sameLine(); ui.textColored(champ.restoreMsg, MUTE) end
  if held == 0 then ui.textColored("No rounds raced yet.", MUTE); return end
  local final = SN.finished(s)
  ui.tabBar("champTabs", nil, function()
    ui.tabItem("Standings", nil, function() champStandings(s, SN.standings(s), final) end)
    ui.tabItem("Round by round", nil, function() champRounds(s) end)
    ui.tabItem("Drivers", nil, function() champDriver(s) end)
    ui.tabItem("Trophies", nil, function() champTrophies(s) end)
  end)
end)

local function meetingUI()
  local m = meetingNow()
  A2.section("BRSCC meeting")
  if not m then
    local q, qc = ui.slider("##qmin", meetQualiMin, 5, 30, "Qualifying: %.0f min", true)
    if qc then meetQualiMin = q end
    local l, lc = ui.slider("##rmin", meetRaceMin, 5, 40, "Races: %.0f min", true)
    if lc then meetRaceMin = l end
    local function start(test)
      local ini = RI.parse(io.load(raceIniPath()))
      local entries = {}
      for _, e in ipairs(RI.entries(ini)) do if e.name ~= SC_NAME then entries[#entries + 1] = e end end
      local nm = MT.new(os.date("%Y%m%d_%H%M%S") .. "_" .. G.trackId .. (test and "_test" or ""), G.trackId, entries,
        test and { qualiMinutes = 3, raceLaps = 3, test = true } or { qualiMinutes = meetQualiMin, raceMinutes = meetRaceMin })
      saveMeeting(nm)
      relaunch(nm, nil)
    end
    -- the championship: the next calendar event, with the season's own field of drivers
    local season = loadSeason()
    A2.section("2026 championship")
    if not season then
      if ui.button("Start the 2026 season (this field of drivers, all year)") then
        local ini = RI.parse(io.load(raceIniPath()))
        local entries = {}
        for _, e in ipairs(RI.entries(ini)) do if e.name ~= SC_NAME then entries[#entries + 1] = e end end
        local limit, at = SN.gridLimit(calendarPitboxes())
        if limit and #entries > limit then
          say(("Too many drivers for the season: %s has %d pit boxes, so the field can be at most %d (the Safety Car takes one). "
            .. "Start a race with %d or fewer cars."):format(R.calendar[at].name, limit + 1, limit, limit), true, true)
          return
        end
        SN.tagEntries(entries, SET.get("playerMasters"), SET.get("playerRookie"))
        local s = SN.new("2026", entries)
        saveSeason(s)
        writeChampPage(s)
        local n, missing = writeCmChampionship(s)
        say(("2026 season started. In Content Manager: Drive > Championships > %s (%d of %d rounds; %d circuits not installed).")
          :format(R.championship.name, n, #R.calendar, #missing), true)
      end
      ui.textWrapped("7 events, 20 rounds; best scores less the 3 lowest (REGS 1.5-1.6). The season keeps the same drivers.")
      local limit, at = SN.gridLimit(calendarPitboxes())
      if limit then ui.textWrapped(("Field size: up to %d drivers (%s has %d pit boxes, one for the Safety Car)."):format(limit, R.calendar[at].name, limit + 1)) end
    elseif SN.finished(season) then
      ui.text("Season complete.")
    else
      local ev = SN.currentEvent(season)
      ui.text(("Next: event %d of %d - %s, %d races"):format(season.event, #R.calendar, ev.name, ev.races))
      local excl, me = {}, nil
      for _, n in ipairs(SN.excluded(season)) do excl[n] = true end
      for _, e in ipairs(season.entries) do if e.isPlayer then me = e.name end end
      if me and excl[me] then
        ui.textWrapped("You can't race this event: excluded (penalty points referral or a Red Warning suspension). " ..
          "The others score in championship order (OURS), then the next event opens to you.")
        if ui.button("Sit out this event: the others race it without you") and SN.sitOut(season, me) then
          saveSeason(season)
          writeChampPage(season)
          syncCmProgress(season)
          say(("Championship: %s run without you. %s Restart Content Manager to see it there."):format(ev.name, SN.finished(season) and "The season is complete."
            or ("Next: " .. SN.currentEvent(season).name .. ".")), true)
        end
      elseif ui.button(("Start championship event: %s"):format(ev.name)) then
        startChampEvent(season)
      end
      ui.textWrapped("Content Manager must have started this session, or AC closes without coming back for the next one.")
      if ui.button("Update the Content Manager championship (after installing circuits)") then
        local n, missing = writeCmChampionship(season)
        say(("Content Manager championship updated: %d of %d rounds (%d circuits not installed). Restart CM to see it.")
          :format(n, #R.calendar, #missing), true)
      end
      ui.textWrapped("Each round is also in Content Manager: Drive > Championships > " .. R.championship.name ..
        ". Launch the next round there and race control takes it from the start.")
      if not ev.track then
        ui.textWrapped("This circuit isn't in AC yet: the event runs at the track loaded now (OURS).")
      end
    end
    A2.section("One-off meeting")
    if ui.button("Start meeting: go to qualifying") then start(false) end
    if SET.get("developer") and ui.button("Start test meeting (3 min qualifying, 3-lap races, never counted)") then start(true) end
    ui.textWrapped("Qualifying, then races 1, 2 and 3 (REGS 2.3.3). The app sets each grid and relaunches AC " ..
      "between sessions (Content Manager must have started AC); this field of drivers stays the same all meeting.")
    return
  end
  local cur = MT.current(m)
  ui.text(("%s  ·  %d drivers"):format(cur and cur.name or "Complete", #m.entries))
  if G.amend or (G.meetingRecorded and G.incidents and #G.incidents > 0) then
    ui.text("Awaiting a stewards' decision or a results update.")
  elseif G.meetingRecorded then
    local nxt = MT.nextSession(m)
    if nxt then
      if G.overMs and G.finishedAt and not G.homeAt then ui.text("Waiting for you to finish your cool-down lap.") end
      if G.autoAt and not G.stayHere then
        ui.text(("Continuing to %s in %d s"):format(nxt.name, math.max(0, G.autoAt - os.time())))
        if ui.button("Stay here") then G.stayHere = true end
      end
      if ui.button(("Continue to %s"):format(nxt.name)) and not G.relaunching then
        local copy = JSON.parse(JSON.stringify(m))
        local grid = MT.advance(copy)
        saveMeeting(copy)
        G.relaunching = true
        relaunch(copy, grid)
      end
    else
      ui.text("Meeting complete. Results are in the reports folder.")
      if not MT.finished(m) then MT.advance(m); saveMeeting(m) end
      if G.overMs and ac.shutdownAssettoCorsa and ui.button("Leave the track") then ac.shutdownAssettoCorsa() end
    end
  else
    ui.textWrapped("When this session ends, its results go into the meeting and the next session is offered here.")
  end
  if m.seasonEvent then ui.text(("Championship event %d: %s"):format(m.seasonEvent, m.eventName or "")) end
  -- the meeting's Final Instructions (briefing.lua), as a real round hands them out
  local okName, trackName = pcall(function() return ac.getTrackName() end)
  local pits
  pcall(function()
    local ev = m.seasonEvent and R.calendar[m.seasonEvent]
    pits = ev and calendarPitboxes()[m.seasonEvent] or nil
  end)
  local b = BR.build(m, { trackName = okName and trackName or nil, pitboxes = pits, neutralisation = SET.get("neutralisation"),
    lightPanels = LP.at(G.trackId) })
  A2.section("Final Instructions")
  if ui.button("Open the Final Instructions") then
    pcall(function()
      local path = ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/final-instructions.html"
      io.save(path, BR.html(b))
      os.openURL("file:///" .. path:gsub("\\", "/"))
    end)
  end
  for _, sec in ipairs(b.sections) do
    if sec.heading == "Timetable" then for _, l in ipairs(sec.lines) do ui.textWrapped(l) end end
  end
  if m.results.race1 then
    A2.section("Meeting standings")
    for k, st in ipairs(MT.standings(m)) do
      ui.text(("%2d  %-24s %3d pts%s"):format(k, st.name, st.points,
        st.penaltyPoints > 0 and ("  (" .. st.penaltyPoints .. " penalty pts)") or ""))
    end
  end
end

-- Clerk of the Course window: race control's own calls, for testing and overriding (they void the session)
script.rcClerk = A2.window("Clerk of the Course", VERSION, function(dt)
  if sim.isOnlineRace then ui.text("BRSCC Race Control is offline-only."); return end
  if not G then ui.text("Waiting for session..."); return end
  if not SET.get("developer") then
    ui.textWrapped("Race control makes the Clerk of the Course's calls itself: the Safety Car, red flags and the rest follow " ..
      "from what happens on track, the same for every driver. Manual calls are a testing tool (Settings > Display > Developer mode).")
    return
  end
  CX.guard("clerkPanel", clerkPanel)
end)

script.rcWindow = A2.window("Race Control", VERSION, function(dt)
  if sim.isOnlineRace then ui.text("BRSCC Race Control is offline-only."); return end
  if not G then ui.text("Waiting for session..."); return end
  local dev = SET.get("developer")
  if dev then ui.text(("%s  |  %s  |  posts: %d (%s)"):format(G.trackId, G.kind or "unsupported session", #G.map, G.mapSource or "?"))
  else
    local okName, trackName = pcall(function() return ac.getTrackName() end)
    ui.text(("%s  ·  %s"):format(okName and trackName or G.trackId,
    G.kind and (G.kind:sub(1, 1):upper() .. G.kind:sub(2)) or "Session not run by race control")) end
  CX.guard("meetingUI", meetingUI)
  CX.guard("championshipUI", championshipUI)
  if dev then
    ui.textWrapped("Clerk of the Course calls (Safety Car, red flag): the BRSCC Clerk of the Course window.")
    if ui.button("Write report now") then writeReport(true) end
  end
  A2.section("Stewards")
  local any = false
  for i = 0, sim.carsCount - 1 do
    local d = G.drivers[i]
    if d and (d.trackLimits > 0 or d.timePenaltyS > 0 or d.penaltyPoints > 0 or d.dsq or #d.pending > 0) then
      any = true
      ui.textWrapped(("%-24s TL %d  +%ds  PP %d%s%s"):format(name(i), d.trackLimits, d.timePenaltyS, d.penaltyPoints,
        #d.pending > 0 and "  DT pending" or "", d.dsq and "  DSQ" or ""))
    end
  end
  if not any then ui.textColored("No decisions yet.", HC.C.mute) end
  A2.section("Log")
  for n = #G.log, math.max(1, #G.log - (dev and 40 or 12)), -1 do ui.textWrapped(G.log[n]) end
end)

-- events --------------------------------------------------------------------------------------
-- CSP can raise a session-start event in the middle of a race (seen in-game, with the field held on the
-- grid). A real start or restart has no laps on the board: only then is the race control state reset.
ac.onSessionStart(function(idx)
  autoStart.done, autoStart.marker, autoStart.next = false, nil, nil   -- a fresh launch reads its marker
  local carry = restartCarry
  restartCarry = nil
  local p = ac.getCar(0)
  if not carry and G and G.kind == "race" and idx == sim.currentSessionIndex and p and (p.lapCount or 0) > 0 then
    ac.log("BRSCC RC: session-start event mid-race ignored (lap " .. p.lapCount .. ")")
    return
  end
  init()
  AI.freshStart(sim.carsCount)          -- nothing race control ordered in the session before may live on in this one
  -- a Case A rerun is the same race: a Clerk intervention still voids it
  if carry and carry.voided and G then
    G.voided = carry.voided
    say("RACE CONTROL TEST (" .. carry.voided .. ") - the restarted race will not count either", true, true)
  end
end)

ac.onCarCollision(-1, function(i)
  if not G or not G.kind or G.redDeclared or sim.isOnlineRace or sim.isReplayActive then return end
  local car = ac.getCar(i)
  if not car then return end
  local with = car.collidedWith
  if with == 0 then return end                       -- the track or a wall: damage only, not a stewards' matter
  local j = with - 1
  local other = ac.getCar(j)
  -- both cars were hit: an excursion just after is justified (NCR App.7 1.6, D.justified), whoever was to blame
  G.hitAt = G.hitAt or {}
  G.hitAt[i], G.hitAt[j] = G.clock, G.clock
  if not other or isSC(i) or isSC(j) then return end
  -- not judged: cars in the pit lane, cars held on the grid or under the red flag
  local function parked(k, c) return c.isInPitlane or (G.held and G.held[k] and not G.startDone) or (G.red and G.red.held[k]) end
  if parked(i, car) or parked(j, other) then return end
  G.incidents = G.incidents or {}
  local a, b = math.min(i, j), math.max(i, j)
  for _, inc in ipairs(G.incidents) do
    if inc.a == a and inc.b == b and G.clock - inc.t < R.contact.pairWindowS then return end   -- one incident
  end
  local function ev(c)
    local function v(p) return { x = p.x, y = p.y, z = p.z } end   -- a copy: CSP reuses the struct
    return { pos = v(c.position), vel = v(c.velocity), look = v(c.look), speedKmh = c.speedKmh, racePos = c.racePosition }
  end
  local ca, cb = ac.getCar(a), ac.getCar(b)
  local L = sim.trackLengthM
  -- under a yellow, the Safety Car, Code 60 or the FCY, contact is judged more strictly
  local neutralised = G.scRestricted or G.neutralActive ~= nil or F.levelFor(G.flags, ca.splinePosition, L) > 0
    or F.levelFor(G.flags, cb.splinePosition, L) > 0
  local post = G.map[S.at(G.map, ca.splinePosition)].name
  G.incidents[#G.incidents + 1] = { a = a, b = b, t = G.clock, ea = ev(ca), eb = ev(cb), neutralised = neutralised, post = post }
  -- only the cars involved are told straight away; everyone sees the decision
  if a == 0 or b == 0 then say(("Incident noted: %s / %s (%s)"):format(name(a), name(b), post), true, false) end
end)

init()
