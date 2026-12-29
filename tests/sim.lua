-- End-to-end simulation: runs the real app script against a fake CSP API (signatures per API_NOTES.md).
--   luajit tests/sim.lua
local APP = "src/brscc_race_control/"
local realIO = io
package.path = APP .. "?.lua;" .. package.path

local pass, fail = 0, 0
local function check(name, ok, extra)
  if ok then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (extra and (": " .. tostring(extra)) or "")) end
end

-- fake world -------------------------------------------------------------------------------
local L, N = 2000, 10
local cars, calls = {}, {}
local sim = {
  isOnlineRace = false, isPaused = false, isReplayActive = false,
  raceSessionType = 3, currentSessionIndex = 0, isSessionStarted = true, isSessionFinished = false,
  currentSessionTime = 0, sessionTimeLeft = 0, carsCount = N, trackLengthM = L, time = 0,
  windowWidth = 1920, windowHeight = 1080,
}
local session = { type = 3, laps = 10, isTimedRace = false, leaderCompletedLaps = 0 }
for i = 0, N - 1 do
  cars[i] = { index = i, isAIControlled = i ~= 0, speedKmh = 0, splinePosition = (0.99 - i * 0.004) % 1,
    lapCount = 0, wheelsOutside = 0, isInPitlane = false, isInPit = false, isRetired = false,
    isRaceFinished = false, isLastLapValid = true, previousLapTimeMs = 60000, racePosition = i + 1,
    collidedWith = 0, collisionDepth = 0, look = { x = 1, y = 0, z = 0 }, side = { x = 0, y = 0, z = 1 },
    velocity = { x = 120 / 3.6, y = 0, z = 0 }, baseKmh = 120, topCap = math.huge, parked = false, bestLapTimeMs = 59000 }
end

-- OLD_CSP=1: behave like CSP 0.2.11 (build 3465), where the car/sim state is an FFI struct and reading a
-- field that version doesn't have THROWS (this is what broke v0.2.0 in-game: no AI track limits, empty trace).
-- The list is the real one, checked against the 0.2.11 lua-sdk (docs/API_NOTES.md, "Verified on 0.2.11"):
-- isRequestingPitStop is the only field we read that 0.2.11 lacks.
local OLD = os.getenv("OLD_CSP") == "1"
local OLD_MISSING = { isRequestingPitStop = true }
local function strict(t)
  return setmetatable(t, { __index = function(_, k)
    if OLD and OLD_MISSING[k] then error("'struct ac_car_state' has no member named '" .. k .. "'", 2) end
  end })
end
if OLD then
  for i = 0, N - 1 do strict(cars[i]) end
  strict(sim)
end

local function rec(name, ...) calls[#calls + 1] = { name, ... } end
local messages, logs = {}, {}
_G.ac = {
  load = function(k) return (_G.STORE or {})[k] end,
  store = function(k, v) _G.STORE = _G.STORE or {}; _G.STORE[k] = v end,
  FlagType = { None = 0, Start = 1, Caution = 2, Stop = 5, ReturnToPits = 8, FasterCar = 12, Finished = 13 },
  PenaltyType = { None = 0, MandatoryPits = 1, TeleportToPits = 2, SlowDown = 3, BlackFlag = 4 },
  SessionType = { Practice = 1, Qualify = 2, Race = 3 },
  FolderID = { ScriptOrigin = 1024, ACDocuments = 31 },
  getSim = function() return sim end,
  getSession = function() return session end,
  hasTrackSpline = function() return true end,
  trackProgressToWorldCoordinate = function(t)
    local d = (t % 1) * L
    local st, r = 600, 400 / math.pi        -- 2 x 600 m straights + 2 hairpins of 400 m
    if d < st then return { x = d, z = 0 } end d = d - st
    if d < 400 then local a = d / r; return { x = st + r * math.sin(a), z = r - r * math.cos(a) } end d = d - 400
    if d < st then return { x = st - d, z = 2 * r } end d = d - st
    local a = d / r; return { x = -r * math.sin(a), z = r + r * math.cos(a) }
  end,
  INIConfig = { trackData = function() return { sections = { SECTION_0 = { IN = { "0.30" }, OUT = { "0.50" }, TEXT = { "Hairpin" } } } } end },
  getCar = function(i) return cars[i] end,
  iterateCars = function()                        -- 1-based loop index, like CSP
    local k = 0
    return function() if k < N then k = k + 1; return k, cars[k - 1] end end
  end,
  getDriverName = function(i) return "Driver " .. i end,
  getTrackFullID = function() return "fake_track" end,
  getFolder = function(id) return id == 1024 and APP or "/tmp/claude-0/brscc-sim-docs" end,
  setMessage = function(t, d, ty) messages[#messages + 1] = d end,
  log = function(m) logs[#logs + 1] = tostring(m); if tostring(m):find("HUD error") then _G.hudError = m end end,
  onSessionStart = function(f) SESSION_START = f end,
  blockSystemMessages = function(re) BLOCKED = (BLOCKED or 0) + 1; return function() BLOCKED = BLOCKED - 1 end end,
  restartAssettoCorsa = function(text) RESTARTS[#RESTARTS + 1] = text end,
  tryToStart = function(instant) TRYSTART = (TRYSTART or 0) + 1; return true end,
  getAppWindows = function()
    local t = {}
    local list = { "BRSCC Flags", "BRSCC Timing", "BRSCC Results", "Some Other App" }
    if SHOW_ALL_APPS then for _, n in ipairs({ "Realtime", "Track Description", "BRSCC Race Control - Settings", "BRSCC Clerk of the Course" }) do list[#list + 1] = n end end
    for _, n in ipairs(list) do
      t[#t + 1] = { name = n:lower():gsub(" ", "_"), title = n, size = { x = 300, y = 120 }, visible = true,
        position = LAYOUT_MOVED and { x = #t * 100, y = 0 } or { x = 0, y = 0 } }   -- untouched: all stacked
    end
    return t
  end,
  accessAppWindow = function(n)
    return { valid = function() return true end, move = function(self, p) rec("move", n, p.x, p.y); return self end,
      setVisible = function(self, v) rec("show", n, v); return self end }
  end,
  onCarCollision = function(_, f) _G.COLLIDE = f end,
}
_G.physics = {
  teleportCarTo = function(i, set) rec("teleport", i, set)
    if set == "PIT" then cars[i].parked, cars[i].isInPit, cars[i].isInPitlane = true, true, true   -- into its box
    else cars[i].splinePosition, cars[i].parked = (0.99 - i * 0.004) % 1, true end end,       -- its grid slot
  setCarPosition = function(i, pos, look) rec("setpos", i) end,
  setGentleStop = function(i, on) rec("gentle", i, on); cars[i].gentle = on or nil; if not on then cars[i].parked = false end end,
  setCarVelocity = function(i, v) rec("setvel", i) end,
  preventAIFromRetiring = function(i) rec("noretire", i) end,
  setAIStopCounter = function(i, s) rec("stopcounter", i, s)      -- a long hold (AI.hold), ended by 0
    if s >= 1000 then cars[i].parked, cars[i].longHold = true, true
    elseif s == 0 and cars[i].longHold then cars[i].parked, cars[i].longHold = false, nil end end,
  blockTeleportingToPits = function() rec("pitblock", true); return function() rec("pitblock", false) end end,
  setAITopSpeed = function(i, v) rec("top", i, v); cars[i].topCap = v end,
  setAIThrottleLimit = function(i, v) rec("throttle", i, v) end,
  setAICaution = function(i, v) rec("caution", i, v) end,
  setAIPitStopRequest = function(i, v) rec("pit", i, v); cars[i].wantsPit = v end,
  setAINoInput = function(i, a) rec("noinput", i, a); cars[i].parked = a end,
  setCarPenalty = function(t, p) rec("penalty", t, p) end,
  setCarFuel = function(i, l) rec("fuel", i, l); cars[i].fuel = l end,
  awakeCar = function(i) rec("awake", i) end,
  overrideRacingFlag = function(f) rec("flag", f); sim.flag = f end,
}
-- an in-memory file system: what the app saves it can load again (meetings, race.ini)
FILES, RESTARTS = {}, {}
_G.io = { fileExists = function(p) return FILES[p] ~= nil end, load = function(p) return FILES[p] end,
  save = function(p, c) rec("save", p, c); FILES[p] = c end, createDir = function() end,
  deleteFile = function(p) FILES[p] = nil end,
  dirExists = function(p) for k in pairs(FILES) do if k:sub(1, #p + 1) == p .. "/" then return true end end; return false end,
  scanDir = function(dir, mask)
    local out = {}
    for k in pairs(FILES) do
      local name = k:sub(#dir + 2)
      if k:sub(1, #dir + 1) == dir .. "/" and not name:find("/") and (not mask or mask == "*" or name:match(mask:gsub("%.", "%%."):gsub("%*", ".*") .. "$")) then out[#out + 1] = name end
    end
    return out
  end }
-- JSON that round-trips Lua tables (as Lua source); enough for the meeting file
local function ser(v)
  local ty = type(v)
  if ty == "table" then
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = "[" .. ser(k) .. "]=" .. ser(x) end
    return "{" .. table.concat(parts, ",") .. "}"
  elseif ty == "string" then return ("%q"):format(v) end
  return tostring(v)
end
_G.JSON = { stringify = ser, parse = function(text)
  if type(text) ~= "string" then return nil end
  local f = loadstring("return " .. text)
  return f and f() or nil
end }
_G.script = {}
-- ui mock: records draw calls so the HUD can be rendered to SVG for a visual check
local draws = {}
local function col(c) return c and ("rgba(%d,%d,%d,%.2f)"):format((c[1] or 1) * 255, (c[2] or 1) * 255, (c[3] or 1) * 255, c[4] or 1) or "#fff" end
local fontStack = {}
_G.ui = setmetatable({
  drawRectFilled = function(a, b, c, r) draws[#draws + 1] = ('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="%s"/>'):format(a.x, a.y, b.x - a.x, b.y - a.y, r or 0, col(c)) end,
  drawRect = function(a, b, c, r, _, t) draws[#draws + 1] = ('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" fill="none" stroke="%s" stroke-width="%.1f"/>'):format(a.x, a.y, b.x - a.x, b.y - a.y, r or 0, col(c), t or 1) end,
  drawTriangleFilled = function(a, b, c, k) draws[#draws + 1] = ('<polygon points="%.1f,%.1f %.1f,%.1f %.1f,%.1f" fill="%s"/>'):format(a.x, a.y, b.x, b.y, c.x, c.y, col(k)) end,
  drawCircleFilled = function(p, r, c) draws[#draws + 1] = ('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>'):format(p.x, p.y, r, col(c)) end,
  pushDWriteFont = function(f) fontStack[#fontStack + 1] = f end,
  popDWriteFont = function() fontStack[#fontStack] = nil end,
  measureDWriteText = function(t, size)
    local bold = (fontStack[#fontStack] or ""):find("Bold")
    local w = 0
    for ch in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w = w + ((ch:match("[A-Z0-9]") and 0.62) or 0.5) end
    return { x = w * size * (bold and 1.04 or 1), y = size * 1.2 }
  end,
  dwriteDrawText = function(t, size, p, c)
    local bold = (fontStack[#fontStack] or ""):find("Bold")
    local family = (fontStack[#fontStack] or ""):match("^[^:;]+") or "Segoe UI"
    t = t:gsub("&", "&amp;"):gsub("<", "&lt;")
    draws[#draws + 1] = ('<text x="%.1f" y="%.1f" font-size="%.1f" font-family="%s,Arial" font-weight="%s" fill="%s" dominant-baseline="hanging">%s</text>'):format(p.x, p.y, size, family, bold and 700 or 400, col(c), t)
  end,
  drawQuadFilled = function(a, b, c, d, k) draws[#draws + 1] = ('<polygon points="%.1f,%.1f %.1f,%.1f %.1f,%.1f %.1f,%.1f" fill="%s"/>'):format(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y, col(k)) end,
  drawLine = function(a, b, k, t) draws[#draws + 1] = ('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="%.1f"/>'):format(a.x, a.y, b.x, b.y, col(k), t or 1) end,
  drawImage = function(src, a, b)
    local dir = os.getenv("HUD_IMAGES")   -- the app folder as a file URL, so previews show the real flag images
    if dir then draws[#draws + 1] = ('<image href="%s/%s" x="%.1f" y="%.1f" width="%.1f" height="%.1f" preserveAspectRatio="none"/>'):format(dir, src, a.x, a.y, b.x - a.x, b.y - a.y) end
  end,
  drawImageQuad = function(src, p1, p2, p3, p4)   -- previews: the strip's bounding box (good enough for a still)
    local dir = os.getenv("HUD_IMAGES")
    if not dir then return end
    local x0, x1 = math.min(p1.x, p4.x), math.max(p2.x, p3.x)
    local y0, y1 = math.min(p1.y, p2.y), math.max(p3.y, p4.y)
    draws[#draws + 1] = ('<image href="%s/%s" x="%.1f" y="%.1f" width="%.1f" height="%.1f" preserveAspectRatio="none"/>'):format(dir, src, x0, y0, x1 - x0, y1 - y0)
  end,
  text = function(t) _G.UI_LINES = _G.UI_LINES or {}; _G.UI_LINES[#_G.UI_LINES + 1] = tostring(t) end,
  textColored = function(t) _G.UI_LINES = _G.UI_LINES or {}; _G.UI_LINES[#_G.UI_LINES + 1] = tostring(t) end,
  textWrapped = function(t) _G.UI_LINES = _G.UI_LINES or {}; _G.UI_LINES[#_G.UI_LINES + 1] = tostring(t) end,
  selectable = function(t) _G.UI_LINES = _G.UI_LINES or {}; _G.UI_LINES[#_G.UI_LINES + 1] = tostring(t) end,
  childWindow = function(_, _, _, _, f) if f then f() end end,
  header = function(t) _G.UI_LINES = _G.UI_LINES or {}; _G.UI_LINES[#_G.UI_LINES + 1] = tostring(t) end,
  checkbox = function(label) if _G.tickBox and label:find(_G.tickBox, 1, true) then _G.tickBox = nil; return true end end,
  button = function(label)
    _G.SEEN_BUTTONS = _G.SEEN_BUTTONS or {}; _G.SEEN_BUTTONS[label] = true
    if _G.press and label == _G.press then _G.press = nil; return true end
  end,
  tabBar = function(_, _, f) f() end,
  sameLine = function() end,
  tabItem = function(_, _, f) f() end,
  slider = function(_, v) return v, false end,
}, { __index = function() return function() end end })
_G.drawsSVG = function(path, W, H)
  local f = realIO.open(path, "w")
  if not f then return end
  f:write(('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d"><defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6d88a3"/><stop offset=".45" stop-color="#9fb3c4"/><stop offset=".46" stop-color="#4c5a48"/><stop offset=".62" stop-color="#2c2f33"/><stop offset="1" stop-color="#111"/></linearGradient></defs><rect width="100%%" height="100%%" fill="url(#g)"/>'):format(W, H))
  local fonts = os.getenv("HUD_FONTS")   -- folder URL holding the bundled TTFs, for a faithful preview
  if fonts then
    f:write(('<style>@font-face{font-family:"DM Mono";font-weight:400;src:url("%s/DMMono-Regular.ttf")}' ..
      '@font-face{font-family:"Barlow Condensed";font-weight:700;src:url("%s/BarlowCondensed-Bold.ttf")}</style>'):format(fonts, fonts))
  end
  f:write(table.concat(draws, "\n"))
  f:write("</svg>")
  f:close()
end
_G.clearDraws = function() draws = {} end
_G.vec2 = function(x, y) return { x = x, y = y } end
-- HUD windows draw from their own origin; the harness shifts every point by the window's place
local OX, OY = 0, 0
for _, k in ipairs({ "drawRectFilled", "drawRect", "drawTriangleFilled", "drawCircleFilled", "drawQuadFilled", "drawLine", "dwriteDrawText", "drawImage", "drawImageQuad" }) do
  local f = rawget(ui, k)
  rawset(ui, k, function(...)
    local a = { ... }
    for i = 1, select("#", ...) do
      local p = a[i]
      if type(p) == "table" and p.x and p.y and not p.r then a[i] = { x = p.x + OX, y = p.y + OY } end
    end
    return f(unpack(a, 1, select("#", ...)))
  end)
end
-- Match the logical 1920x1080 A2 reset layout for snapshot review.
local WINDOWS = {
  { "rcWinFlags", 650, 37 }, { "rcWinStrip", 1576, 879 }, { "rcWinMessages", 650, 169 },
  { "rcWinTiming", 40, 859 }, { "rcWinRecord", 1590, 37 }, { "rcWinPitBoard", 1726, 217 },
  { "rcWinResults", 615, 283 }, { "rcWinStart", 40, 49 }, { "rcWinLeaderboard", 40, 173 }
}
_G.drawWindows = function()
  FRAME = (FRAME or 0) + 1
  for _, w in ipairs(WINDOWS) do
    -- the results table is ~120 text draws; the harness's text measuring is slow, so draw it every 20th frame
    if w[1] ~= "rcWinResults" or FRAME % 20 == 0 then OX, OY = w[2], w[3]; script[w[1]](); OX, OY = 0, 0 end
  end
end
_G.rgbm = setmetatable({ colors = {} }, { __call = function(_, r, g, b, m) return { r, g, b, m, r = r, g = g, b = b, mult = m } end })

-- how the field uses this circuit (tlzones.lua): known already, nobody runs wide anywhere; line = { from, to, wheels }
function USE(line)
  local b = {}
  for k = 0, math.ceil(L / 25) - 1 do
    local o = { 0, 0, 0, 0 }
    if line and k * 25 >= line[1] and k * 25 < line[2] then o[line[3]] = 100 end
    b[#b + 1] = { k, 200, o[1], o[2], o[3], o[4] }
  end
  FILES[ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/tracklimits/fake_track_use.json"] = JSON.stringify({ v = 2, b = b })
end
USE()
dofile(APP .. "brscc_race_control.lua")
require("settings").set("standingStart", false)   -- scenarios 0-8 use AC's plain start; section 9 tests ours
require("settings").set("coolDownLap", false)   -- AC ends these races itself; our own flag has its own section below

-- simple physics: cars move at min(base, AI cap); car 0 (player) is scripted -------------------
local t, dt = 0, 0.05
rawset(ui, "time", function() return t end)   -- the UI clock follows sim time (in AC it's ImGui's own clock)
PRESTART, T0 = false, 0
local function tick(n, f)
  for _ = 1, n do
    t = t + dt
    sim.currentSessionTime = PRESTART and -1.7976931348623157e308 or (t - T0) * 1000
    for i = 0, N - 1 do
      local c = cars[i]
      if f then f(i, c) end
      if not c.stopped and not c.parked and not c.gentle then
        local v = c.isAIControlled and math.min(c.baseKmh, c.topCap) or c.baseKmh
        c.speedKmh = v
        local s = c.splinePosition + v / 3.6 * dt / L
        if s >= 1 then s = s - 1; c.lapCount = c.lapCount + 1 end
        c.splinePosition = s
      else
        c.speedKmh = 0
      end
      c.position = { x = c.splinePosition * L, y = 0, z = 0 }
    end
    script.rcUpdate(dt)
    clearDraws()
    drawWindows()
    if _G.afterHud then _G.afterHud() end
    script.rcWindow(dt)
    script.rcClerk(dt)
    script.rcSettings(dt)
    sim.time = t * 1000
  end
end
local function lastTop(i)
  for k = #calls, 1, -1 do if calls[k][1] == "top" and calls[k][2] == i then return calls[k][3] end end
end

-- 0. pre-start: the grid waits with AC's clock at -DBL_MAX, then the race goes green with car 5
--    stalled on its grid slot. Found in-game on v0.2.1: gaps showed the tail of DBL_MAX, and a car
--    that never launched was never a hazard (it never reached the 50 km/h arming speed).
local absurd = false
_G.afterHud = function()
  for _, d in ipairs(draws) do if d:find("%d%d%d%d%d%d%d%d%d%d") then absurd = true end end
end
for i = 0, N - 1 do cars[i].parked = true end
PRESTART = true; sim.isSessionStarted = false
tick(100)                                     -- 5 s on the grid before the start
PRESTART = false; sim.isSessionStarted = true; T0 = t
for i = 0, N - 1 do if i ~= 5 then cars[i].parked = false end end
tick(200)                                     -- 10 s of racing, car 5 still stalled
check("pre-start: no absurd numbers on the HUD (gaps from the -DBL_MAX clock)", not absurd)
local stallLog = table.concat(logs, " | ")
check("grid stall: a car that never launched is a hazard", stallLog:find("Driver 5 stopped") ~= nil, stallLog:sub(1, 300))
cars[5].parked = false
tick(200)                                     -- it gets going; flags clear behind it
_G.afterHud = nil

-- 1. race running for 20 s: no flags, no limits
tick(400)
check("green racing: no AI caps", lastTop(3) == nil, lastTop(3))
check("green racing: AC flag untouched", sim.flag == nil or sim.flag == 0, sim.flag)

-- 2. car 9 (last on the road) stops on track at its current spot -> double yellow there
cars[9].stopped = true
tick(60)  -- 3 s
check("incident announced", table.concat(logs, " | "):find("Driver 9 stopped") ~= nil)
-- run until cars approach car 9's position from behind (they lap round)
local SNAP = os.getenv("HUD_SNAPSHOTS")   -- directory to write HUD SVGs into (optional)
local snapped = {}
local function snap(name) if SNAP and not snapped[name] then snapped[name] = true; drawsSVG(SNAP .. "/" .. name .. ".svg", 1920, 1080) end end
_G.afterHud = function()
  local d = ((cars[9].splinePosition - cars[0].splinePosition) % 1) * L
  if cars[9].stopped and d > 150 and d < 260 then snap("practice_double_yellow") end
end
local sawCap, minCap, pastCapped = false, math.huge, 0
tick(1200, function(i, c)
  if i ~= 9 and c.isAIControlled and c.topCap < math.huge then
    sawCap = true
    minCap = math.min(minCap, c.topCap)
    local ahead = ((c.splinePosition - cars[9].splinePosition) % 1) * L   -- metres past car 9
    if ahead > 15 and ahead < 100 then pastCapped = pastCapped + 1 end
  end
end)
check("AI capped approaching the incident", sawCap)
check("no AI capped after passing the incident (green after, App.8 1.8)", pastCapped == 0, pastCapped)
check("AI crawls past double yellow (<= 50 km/h near hazard)", minCap <= 50, minCap)

-- 3. player passes under yellow? (player is car 0; it should get the Caution flag near the incident)
local flagCalls = 0
for _, c in ipairs(calls) do if c[1] == "flag" then flagCalls = flagCalls + 1 end end
check("AC race flag never overridden (v0.1.2: may have sent AI to the pits)", flagCalls == 0, flagCalls)

-- 4. car 9, stopped on track a minute, has been recovered by the marshals -> flags clear, AI caps released
check("marshals recovered the car stopped on track (R.marshal.recoverAfterS)",
  table.concat(logs, " | "):find("Driver 9: car recovered by the marshals %- out of the race") ~= nil)
tick(2)
local parked9 = false
for _, c in ipairs(calls) do if c[1] == "stopcounter" and c[2] == 9 and c[3] >= 1000 then parked9 = true end end
check("marshals: the recovered car stays parked in its box (out of the race)", parked9)
cars[9].stopped, cars[9].parked, cars[9].isInPit, cars[9].isInPitlane = false, false, false, false   -- rejoins
tick(400)
local released = true
for i = 1, N - 1 do if cars[i].topCap < math.huge then released = false end end
check("AI caps released after clear", released)


-- 5a. kerbs don't count: all four wheels outside AC's area but on a kerb surface (ext type 4)
local function wheels(valid, ext)
  local w = {}
  for k = 0, 3 do w[k] = { surfaceValidTrack = valid, surfaceExtendedType = ext, surfacePitlane = false } end
  return w
end
cars[0].wheels = wheels(false, 4); cars[0].wheelsOutside = 4; tick(20)
cars[0].wheels = wheels(true, 0); cars[0].wheelsOutside = 0; tick(30)
local kerbCalls = 0
for _, c in ipairs(calls) do if c[1] == "penalty" then kerbCalls = kerbCalls + 1 end end
check("kerb riding is not a breach", kerbCalls == 0)

-- 5b. player: one 0.5 s excursion onto grass (ext 2) per lap -> noted, warning, 5 s, 10 s, DT, black
local function waitLap(c)
  local l = c.lapCount
  while c.lapCount == l do tick(10) end
  tick(20)
end
for n = 1, 6 do
  cars[0].wheels = wheels(false, 2); cars[0].wheelsOutside = 2; tick(10)
  cars[0].wheels = wheels(true, 0); cars[0].wheelsOutside = 0; tick(30)
  if n == 5 then tick(2); snap("practice_drive_through") end
  if n < 6 then waitLap(cars[0]) end
end
-- a 2nd excursion in the same lap as a signal must NOT escalate (App.7 1.11): checked in unit tests
check("HUD drew without errors through yellow + penalties", _G.hudError == nil, _G.hudError)
local pens = {}
for _, c in ipairs(calls) do if c[1] == "penalty" then pens[#pens + 1] = c[2] end end
check("player drive-through via AC MandatoryPits", pens[1] == 1, pens[1])
check("player black flag via AC BlackFlag", pens[2] == 4, pens[2])


-- 6. AI drive-through: AI car 4 goes off once per lap, 5 times -> pit request
for n = 1, 5 do
  cars[4].wheelsOutside = 1; tick(10); cars[4].wheelsOutside = 0; tick(30)
  if n < 5 then waitLap(cars[4]); tick(math.ceil(require("rules").trackLimitIncidentS / dt)) end   -- a separate incident each time
end
check("AI sent to pits for drive-through", cars[4].wantsPit == true)
cars[4].isInPitlane = true; tick(10); cars[4].isInPitlane = false; tick(10)
local served = false
for _, m in ipairs(messages) do if m:find("Driver 4: drive%-through served") then served = true end end
-- (AI messages aren't sent to setMessage; check via the window log instead)
check("AI drive-through registered served (no DSQ later)", (function()
  tick(20 * 60 * 2)   -- 2 more minutes: would be > 3 laps if unserved
  for _, c in ipairs(calls) do if c[1] == "stopcounter" and c[2] == 4 and c[3] >= 1000 then return false end end
  return true end)())

-- 6b. pit guard: car 6 asks to pit with no reason and is short of fuel
if OLD then
  check("OLD CSP: missing fields reported, not fatal", true)
else
cars[6].isRequestingPitStop = true; cars[6].fuel = 1; cars[6].fuelPerLap = 1.2; cars[6].maxFuel = 45
tick(4)
local cancelled, fuelled = false, false
for _, c in ipairs(calls) do
  if c[1] == "pit" and c[2] == 6 and c[3] == false then cancelled = true end
  if c[1] == "fuel" and c[2] == 6 then fuelled = true end
end
check("unscheduled AI pit request cancelled", cancelled)
check("under-fuelled AI topped up to enough to finish (laps left + 1.5)", fuelled and cars[6].fuel >= 1.8, cars[6].fuel)
cars[6].isRequestingPitStop = false
-- 6c. a timed race starts the AI on ~1 L, and AC says 0 L/lap until a lap is done: topped up from the track length
cars[7].fuel = 0.1; cars[7].fuelPerLap = 0; cars[7].maxFuel = 45
tick(4)
check("AI short of fuel with no consumption figure yet still topped up (track-length estimate)", cars[7].fuel > 0.6, cars[7].fuel)
end
-- drive-through served -> request switched OFF again (v0.1.1 left it on)
local off4 = false
for _, c in ipairs(calls) do if c[1] == "pit" and c[2] == 4 and c[3] == false then off4 = true end end
check("pit request cleared after drive-through served", off4)

-- 6c. race-mode HUD: pit board + line board shown just after crossing the line
require("settings").set("hudMode", "race")
_G.afterHud = nil
do local l = cars[1].lapCount; local l0 = cars[0].lapCount
  while cars[0].lapCount == l0 do tick(1) end
  tick(10); snap("race_mode_pitboard") end
check("race-mode HUD drew without errors", _G.hudError == nil, _G.hudError)
require("settings").set("hudMode", "practice")

-- 7. finish + report
for i = 0, N - 1 do cars[i].isRaceFinished = true end
sim.isSessionFinished = true
tick(2)
-- the cool-down lap: AC's AI parks after the flag; a finished car stopped on track is no incident (seen in-game
-- 2026-12-12: yellows called for every car pulling up at Abbey)
do
  local n0 = #logs
  for i = 1, 4 do cars[i].stopped = true end
  tick(math.ceil(8 / dt))
  local yellows = 0
  for k = n0 + 1, #logs do if logs[k]:find("stopped/off", 1, true) then yellows = yellows + 1 end end
  check("cool-down: finished cars parking raise no yellow flags", yellows == 0, yellows)
  for i = 1, 4 do cars[i].stopped = false end
end
local saved = nil
for _, c in ipairs(calls) do if c[1] == "save" and c[2]:match("%.txt$") then saved = c[3] end end
check("report written", saved ~= nil)
local trace = nil
for _, c in ipairs(calls) do if c[1] == "save" and c[2]:match("_trace%.csv$") then trace = c[3] end end
check("trace csv written", trace ~= nil)
-- REGS 2.4.3: a car that carries on past the flag and crosses the line again is penalised (once)
do
  local n0 = #logs
  tick(1400)                                    -- 70 s at 120 km/h: every car crosses the line again
  local log = table.concat(logs, " | ", n0 + 1)
  check("line twice: crossing again after the flag penalised (REGS 2.4.3)",
    log:find("Driver 0: %+5s time penalty %- crossing the finish line again") ~= nil)
  local _, k = log:gsub("[^|]*crossing the finish line again", "")
  check("line twice: once, and not the AI (race control sends them to the pits)", k == 1, k)
  check("after the flag: the AI are sent to the pit lane (REGS 2.8)", cars[5].wantsPit == true and cars[2].wantsPit == true)
end
local exc = nil
for _, c in ipairs(calls) do if c[1] == "save" and c[2]:match("_excursions%.csv$") then exc = c[3] end end
check("excursions csv written with grass + kerb rows", exc ~= nil and exc:find("x2/x2/x2/x2") ~= nil and exc:find("x4/x4/x4/x4,0") ~= nil, exc and exc:sub(1, 300))
if trace then
  local rows, capped = 0, 0
  for line in trace:gmatch("[^\r\n]+") do rows = rows + 1; if line:match(",1,[%d.]+,%d+,[%d.]+,%d+,") then capped = capped + 1 end end
  check("trace has rows for every car", rows > 1000, rows)
  check("trace records AI caps during the yellow", capped > 0, capped)
  print(("trace: %d rows, %d with an AI cap"):format(rows, capped))
end
if saved then
  check("report marked provisional", saved:find("PROVISIONAL") ~= nil)
  check("report has compatibility section", saved:find("COMPATIBILITY") ~= nil)
  if OLD then check("report lists the missing CSP fields", saved:find("isRequestingPitStop") ~= nil) end
  check("player DSQ in report", saved:find("DSQ%s+#%d+%s+Driver 0") ~= nil)
  print("---- report head ----")
  local n = 0
  for line in saved:gmatch("[^\r\n]+") do n = n + 1; if n <= 70 then print(line) end end
  print("---------------------")
end

-- 7b. first launch: the default panel layout was placed once, only our windows moved
do
  local moves, other = 0, false
  for _, c in ipairs(calls) do if c[1] == "move" then moves = moves + 1; if c[2] == "some_other_app" then other = true end end end
  check("layout: our panels placed once on first launch", moves == 3, moves)
  check("layout: other apps left alone", not other)
  check("layout: remembered", require("settings").get("layoutApplied") == true)
  local shown0 = 0
  for _, c in ipairs(calls) do if c[1] == "show" then shown0 = shown0 + 1 end end
  check("layout: first launch only places panels, never opens ones the driver closed", shown0 == 0, shown0)
  _G.press = "Put every panel in its place"
  pcall(script.rcSettings, 0)
  local shown, otherShown = 0, false
  for _, c in ipairs(calls) do if c[1] == "show" then shown = shown + 1; if c[2] == "some_other_app" then otherShown = true end end end
  check("layout: the button opens every BRSCC panel and places it", shown == 3 and not otherShown, shown)
end

-- 7c. Show everything (developer): every BRSCC window opened, then every other open app arranged round our panels
do
  SHOW_ALL_APPS = true
  local c0 = #calls
  require("settings").set("developer", true)
  _G.press = "Show everything: open every window and arrange all apps"
  pcall(script.rcSettings, 0)
  local function since(kind, who)
    local n = 0
    for k = c0 + 1, #calls do local c = calls[k]; if c[1] == kind and (not who or c[2] == who) then n = n + 1 end end
    return n
  end
  check("show everything: control windows opened", since("show", "brscc_race_control_-_settings") == 1 and since("show", "brscc_clerk_of_the_course") == 1)
  check("show everything: other apps not moved before they've sized themselves", since("move", "realtime") == 0)
  tick(math.ceil(1 / dt))                          -- the UI clock moves on
  pcall(script.rcSettings, 0)
  check("show everything: other apps arranged, none closed", since("move", "realtime") == 1 and since("move", "track_description") == 1
    and since("show", "realtime") == 0, since("move", "realtime"))
  check("show everything: developer mode on", require("settings").get("developer") == true)
  SHOW_ALL_APPS = false
  _G.tickBox = "Show sample content in every panel, while I move them"; pcall(script.rcSettings, 0)   -- untick it again
  require("settings").set("developer", false)
end

-- 8. a full meeting (M1): start it, qualify, relaunch, race 1, continue to race 2.
--    AC's side of a relaunch is played here: race.ini becomes what the app wrote, a new session starts.
do
  local DOCS = ac.getFolder(ac.FolderID.ACDocuments)
  local INI = DOCS .. "/cfg/race.ini"
  local lines = { "[RACE]", "CARS=" .. (N + 1), "TRACK=fake_track", "" }
  for i = 0, N - 1 do
    lines[#lines + 1] = "[CAR_" .. i .. "]"; lines[#lines + 1] = "DRIVER_NAME=Driver " .. i
    lines[#lines + 1] = i == 0 and "MODEL=-" or "MODEL=mx5"; lines[#lines + 1] = ""
  end
  -- a Safety Car left in race.ini from an earlier race: never a competitor
  lines[#lines + 1] = "[CAR_" .. N .. "]"; lines[#lines + 1] = "DRIVER_NAME=Safety Car"; lines[#lines + 1] = "MODEL=bmw_1m"
  lines[#lines + 1] = ""
  lines[#lines + 1] = "[SESSION_0]"; lines[#lines + 1] = "NAME=Quick Race"; lines[#lines + 1] = "TYPE=3"
  FILES[INI] = table.concat(lines, string.char(13, 10))
  local RI = require("raceini")
  local function relaunchInto(kind)
    FILES[INI] = RESTARTS[#RESTARTS]
    sim.raceSessionType, session.type, sim.isSessionFinished = kind, kind, false
    for i = 0, N - 1 do
      local c = cars[i]
      c.lapCount, c.isRaceFinished, c.stopped, c.parked, c.isInPitlane = 0, false, false, false, false
      c.splinePosition, c.wheelsOutside, c.topCap = (0.99 - i * 0.004) % 1, 0, math.huge
    end
    T0 = t
    local started = sim.isSessionStarted
    sim.isSessionStarted, TRYSTART = false, 0
    SESSION_START()
    tick(1)
    sim.isSessionStarted = started
    AUTOPRESSES = (AUTOPRESSES or 0) + TRYSTART
  end
  local function active() return JSON.parse(FILES[DOCS .. "/brscc-race-control/meetings/active.json"]) end

  -- the championship: a season is started with this field of drivers (REGS 1.5); its first event is offered
  _G.press = "Start the 2026 season (this field of drivers, all year)"; tick(1)
  local sf = FILES[DOCS .. "/brscc-race-control/seasons/active.json"]
  local season = sf and JSON.parse(sf)
  check("season: started with the field (no Safety Car)", season and #season.entries == N and season.event == 1,
    season and #season.entries)
  local tagged = 0
  for _, e in ipairs(season and season.entries or {}) do if e.masters or e.rookie then tagged = tagged + 1 end end
  check("season: some AI drivers in the Masters / Rookie trophies (OURS)", tagged > 0, tagged)
  _G.SEEN_BUTTONS = {}; tick(1)
  check("season: first event offered (Snetterton 300)", _G.SEEN_BUTTONS["Start championship event: Snetterton 300"] == true)
  _G.press = "Start meeting: go to qualifying"; tick(1)
  check("meeting: start relaunches into qualifying", #RESTARTS == 1 and RESTARTS[1]:find("NAME=Qualifying") ~= nil
    and RESTARTS[1]:find("TYPE=2") ~= nil, RESTARTS[1])
  check("meeting: saved", active() ~= nil and active().session == 1)
  -- AC comes back on its setup screen: race control presses Drive itself, once, only after its own relaunch
  local AUTO = DOCS .. "/brscc-race-control/meetings/autostart.json"
  check("relaunch: the straight-to-the-car marker is written", FILES[AUTO] ~= nil and FILES[AUTO]:find("Qualifying", 1, true) ~= nil)

  sim.sessionTimeLeft = 600000
  relaunchInto(ac.SessionType.Qualify)
  check("relaunch: race control presses Drive on the setup screen (ac.tryToStart), marker used up",
    AUTOPRESSES == 1 and FILES[DOCS .. "/brscc-race-control/meetings/autostart.json"] == nil, AUTOPRESSES)
  cars[0].previousLapTimeMs = 61000                        -- the player qualifies slowest
  tick(3800)                                               -- 3+ laps each
  -- the Leaderboard goes by valid laps: a quicker one that AC still holds but race control deleted doesn't count
  do
    local set = require("settings")
    local mode, best = set.get("hudMode"), cars[3].bestLapTimeMs
    set.set("hudMode", "practice"); cars[3].bestLapTimeMs, cars[0].bestLapTimeMs = 50000, 40000
    tick(20)
    local text = table.concat(draws, " ")
    check("quali board: no negative gaps", not text:find(">+-", 1, true) and text:find(">+1.000<", 1, true) ~= nil,
      (text:match(">%+[^<]*<") or "no gap drawn"))
    set.set("hudMode", mode); cars[3].bestLapTimeMs, cars[0].bestLapTimeMs = best, nil
  end
  -- red flag in qualifying (REGS 2.6.1): car 9 stops on the track -> red, every AI sent to the pit lane;
  -- the marshals recover car 9 (out of the session, REGS 2.3.4); circuit clear -> the session resumes
  do
    local q0 = #logs
    local qlog = function() return table.concat(logs, " | ", q0 + 1) end
    cars[9].stopped = true
    tick(math.ceil(25 / dt))
    check("quali red: a car stopped on track brings out the red flag", qlog():find("RED FLAG %- session stopped") ~= nil)
    check("quali red: the AI sent to the pit lane", cars[3].wantsPit == true)
    tick(math.ceil(40 / dt))
    check("quali red: still red while cars are out on track", qlog():find("GREEN %- the session resumes") == nil)
    for i = 0, N - 1 do                                     -- the field (and the player) reach their boxes
      if i ~= 9 then cars[i].isInPitlane, cars[i].isInPit, cars[i].parked = true, true, true end
    end
    tick(math.ceil(70 / dt))
    check("quali red: the stopped car recovered, out of the session (REGS 2.3.4)",
      qlog():find("Driver 9: car recovered by the marshals %- out of the session %(REGS 2.3.4%)") ~= nil)
    check("quali red: the session resumes once clear", qlog():find("GREEN %- the session resumes") ~= nil)
    check("quali red: pit requests withdrawn at the green", cars[3].wantsPit == false)
    local held = false
    for _, c in ipairs(calls) do if c[1] == "stopcounter" and c[2] == 3 and c[3] > 0 then held = true end end
    check("quali red: an AI in its box was held there", held)
    for i = 0, N - 1 do if i ~= 9 then cars[i].isInPitlane, cars[i].isInPit, cars[i].parked = false, false, false end end   -- back out (9 stays: out of the session)
    cars[9].stopped = false
  end
  -- the clock runs out; AC never says "finished" to Lua: race control waits for every car to cross again
  sim.sessionTimeLeft = 0; tick(20)
  check("meeting: qualifying not over the moment time runs out", active().results.qualifying == nil)
  -- the first car to take the flag parks on the circuit: no incident and no red while the others finish their laps
  do
    local q0, l0, first = #logs, {}, nil
    for i = 0, N - 1 do l0[i] = cars[i].lapCount end
    for _ = 1, 1300 do
      tick(1)
      for i = 0, N - 1 do if i ~= 9 and cars[i].lapCount > l0[i] then first = i end end
      if first then break end
    end
    -- it slows hard with a car right behind: no brake test after the flag
    local behind = cars[first == 1 and 2 or 1]
    behind.splinePosition = (cars[first].splinePosition - 8 / L) % 1
    cars[first].baseKmh = 40; tick(10); cars[first].baseKmh = 120
    check("quali end: slowing down after the flag is no brake test",
      not table.concat(logs, " | ", q0 + 1):find("Driver " .. first .. ":[^|]*braked abnormally"))
    cars[first].stopped = true
    tick(math.ceil(25 / dt))
    local qlog = table.concat(logs, " | ", q0 + 1)
    check("quali end: a car parked after the flag is no incident and brings no red",
      not qlog:find("Incident: Driver " .. first .. " ") and not qlog:find("RED FLAG"), qlog:sub(1, 300))
    cars[first].stopped = false
    check("quali end: an AI that has taken the flag is sent to the pit lane", first == 0 or cars[first].wantsPit == true)
  end
  tick(1300)
  local m = active()
  check("meeting: qualifying recorded", m and m.results.qualifying ~= nil and #m.results.qualifying.order == N)
  check("meeting: player qualified last", m and m.results.qualifying.order[N] == "Driver 0",
    m and table.concat(m.results.qualifying.order, ","))

  _G.press = "Continue to Race 1"; tick(1)
  local r1 = RI.parse(RESTARTS[#RESTARTS] or "")
  check("meeting: race 1 relaunch written", #RESTARTS == 2 and r1.sections.SESSION_0.NAME == "Race 1")
  check("meeting: the Safety Car is entered for the race", RESTARTS[2]:find("DRIVER_NAME=Safety Car") ~= nil
    and RESTARTS[2]:find("MODEL=bmw_1m") ~= nil)
  check("meeting: no Safety Car in qualifying", RESTARTS[1]:find("Safety Car") == nil)
  check("meeting: player starts from the back", r1.sections.SESSION_0.STARTING_POSITION == tostring(N),
    r1.sections.SESSION_0.STARTING_POSITION)
  check("meeting: entry list written back", r1.sections.CAR_1.DRIVER_NAME == m.results.qualifying.order[1],
    r1.sections.CAR_1.DRIVER_NAME)

  relaunchInto(ac.SessionType.Race)
  cars[0].previousLapTimeMs = 60000
  tick(400)
  require("settings").set("developer", true)
  _G.press = "Write report now"; tick(2)
  require("settings").set("developer", false)
  check("diagnostic export keeps Race 1 live", active().results.race1 == nil and #RESTARTS == 2)
  local function pitBlocked() local on; for _, c in ipairs(calls) do if c[1] == "pitblock" then on = c[2] end end return on end
  check("race end: AC can't send cars to the pits while the player races", pitBlocked() == true, tostring(pitBlocked()))
  cars[0].isRaceFinished = true; sim.isSessionFinished = true; tick(40)   -- the player finishes first (past R.finishSettleS)
  check("race end: AC may take the player in after their flag (or its fade strobes)", pitBlocked() == false, tostring(pitBlocked()))
  check("meeting: race not called when only the player has finished", active().results.race1 == nil)
  for i = 1, N - 1 do cars[i].isRaceFinished = true end   -- then the rest take the flag
  tick(30)    -- no lap comes with it here: past R.finishSettleS
  m = active()
  local r = m and m.results.race1
  check("meeting: race 1 recorded once every car took the flag", r ~= nil, m and m.session)
  if r then
    local cls = 0
    for _, row in ipairs(r.rows) do if row.classified then cls = cls + 1 end end
    check("meeting: all finishers classified (Art.1.11)", cls == N, cls)
    check("meeting: winner has 100 points", r.rows[1].points == 100 or r.rows[1].points == 101, r.rows[1].points)
  end
  tick(20)
  clearDraws(); script.rcWinResults()
  local txt = table.concat(draws, string.char(10))
  check("results window: race 1, provisional, with meeting standings",
    txt:find(">RACE 1<") ~= nil and txt:find("PROVISIONAL") ~= nil and txt:find(">MEETING<") ~= nil, txt:sub(1, 300))
  check("results window drew without errors", _G.hudError == nil, _G.hudError)
  local first = r.rows[1]
  local who = cars[first.i]
  who.lapCount = who.lapCount + 1
  tick(2)
  local amended = active()
  local corrected
  for _, row in ipairs(amended.results.race1.rows) do
    if row.i == first.i then corrected = row end
    check("cooldown rescore does not duplicate points " .. row.i, amended.drivers[row.name].points == row.points)
  end
  check("cooldown crossing cannot add distance", corrected.laps == first.laps)
  check("cooldown penalty reaches the meeting", corrected.penaltyS == first.penaltyS + 5)
  r = amended.results.race1
  _G.press = "Continue to Race 2"; tick(1)
  check("meeting: race 2 relaunch from race 1's result", #RESTARTS == 3 and
    RI.parse(RESTARTS[3]).sections.CAR_1.DRIVER_NAME == (r and r.order[1] ~= "Driver 0" and r.order[1] or r and r.order[2]),
    RESTARTS[3] and RI.parse(RESTARTS[3]).sections.CAR_1.DRIVER_NAME)
end

-- 9. standing start (REGS 2.5, NCR App.6) on AC's own grid start: the boards follow AC's countdown, red
--    lights for the last 5 s; car 3 creeps 2 m forward just before lights out -> jump start (+10 s)
do
  require("settings").set("standingStart", true)
  sim.raceSessionType, session.type, sim.isSessionFinished = ac.SessionType.Race, ac.SessionType.Race, false
  for i = 0, N - 1 do
    local c = cars[i]
    c.lapCount, c.isRaceFinished, c.parked, c.isInPitlane, c.isRetired = 0, false, false, false, false
    c.splinePosition, c.wheelsOutside, c.topCap, c.stopped = (0.99 - i * 0.004) % 1, 0, math.huge, true
  end
  PRESTART = true; sim.isSessionStarted = false; SESSION_START()
  local seen, crept, left = {}, false, 70
  local nlog0 = #logs
  while left > 0 do
    sim.timeToSessionStart = left * 1000
    tick(1)
    local d = table.concat(draws, " ")
    for _, b in ipairs({ "1 MIN BOARD", "30 SEC BOARD", "5 SEC BOARD", "RED LIGHTS" }) do
      if d:find(b, 1, true) then seen[b] = true end
    end
    local _, circles = d:gsub("<circle", "")
    if d:find("RED LIGHTS", 1, true) and circles >= 5 then
      seen.gantry = true
      if SNAP and not snapped.gantry then snap("race_red_lights") end
    end
    -- AC can show a car moving for a moment as the grid is placed (in-game, Cadwell 2026-12-18): no incident
    cars[8].stopped, cars[8].baseKmh = not (left < 60 and left > 59.9), 60
    if left < 0.6 and not crept then cars[3].splinePosition = cars[3].splinePosition + 2 / L; crept = true end
    left = left - dt
  end
  sim.timeToSessionStart = -1
  PRESTART = false; sim.isSessionStarted = true; T0 = t
  for i = 0, N - 1 do cars[i].stopped = false end
  tick(math.ceil(3 / dt))
  for _, b in ipairs({ "1 MIN BOARD", "30 SEC BOARD", "5 SEC BOARD", "RED LIGHTS" }) do
    check("start: " .. b .. " shown on AC's countdown", seen[b] == true)
  end
  check("start: the gantry's red lights drawn with the RED LIGHTS signal", seen.gantry == true)
  local log = table.concat(logs, " | ", nlog0 + 1)
  check("start: lights out", log:find("Lights out") ~= nil)
  check("start: jump start penalised (NCR App.6 Art.7)", log:find("Driver 3: %+10s time penalty %- false start") ~= nil,
    log:match("Driver 3:[^|]*"))
  check("start: no incident called on the grid before the lights", log:find("Incident:", 1, true) == nil, log:match("Incident:[^|]*"))
  cars[8].baseKmh = 120
  check("start: no jump for a car that held still", log:find("Driver 5: %+10s") == nil)
end

-- 10. blue flags (NCR App.8 1.7c): car 2, a lap up, sits 15 m behind the player (car 0), who doesn't let
--     it by (lapped AI yield by themselves, App.7 1.5)
do
  tick(1300, function(k, c)                                -- a full lap, car 2 held 15 m behind the player
    if k == 2 then
      c.lapCount = cars[0].lapCount + 1
      c.splinePosition = (cars[0].splinePosition - 15 / L) % 1
    end
  end)
  check("blue: ignoring waved blues is penalised (R.offences)", table.concat(logs, " | "):find("Driver 0: %+5s time penalty %- ignoring waved blue") ~= nil)
  check("blue: the lapping car isn't penalised", table.concat(logs, " | "):find("Driver 2: [^|]*ignoring waved blue") == nil)
end

-- 10b. pit-lane speeding (REGS 2.7.4): the AI is held to the limit in the pit lane (AC's own limiter is 80);
--      the player (not capped) through the pit lane at 80 km/h is penalised
do
  local base0 = cars[0].baseKmh
  cars[6].isInPitlane = true; cars[6].baseKmh = 80; cars[0].isInPitlane = true; cars[0].baseKmh = 80
  tick(400)                                    -- 20 s down the pit lane at 80 km/h (about 440 m)
  check("pit lane: the AI held to the limit (AC's limiter is 80 km/h)", cars[6].topCap <= require("rules").pitLimitKmh, cars[6].topCap)
  cars[6].isInPitlane = false; cars[6].baseKmh = 120; cars[0].isInPitlane = false; cars[0].baseKmh = base0; tick(2)
  check("pit speeding penalised (R.offences)", table.concat(logs, " | "):find("Driver 0: %+5s time penalty %- pit lane speeding, 80 km/h") ~= nil)
  check("pit lane: the capped AI isn't penalised", table.concat(logs, " | "):find("Driver 6: %+5s time penalty %- pit lane speeding") == nil)
  -- car 7 keeps to 55 km/h, then accelerates to 85 over the last 60 m before the exit: AC's pit area runs
  -- past the speed-limit line, so that isn't speeding
  cars[7].isInPitlane = true; cars[7].baseKmh = 55
  tick(160)
  cars[7].baseKmh = 85
  tick(50)                                     -- 2.5 s at 85 km/h: about 60 m
  cars[7].isInPitlane = false; cars[7].baseKmh = 120; tick(2)
  check("no pit speeding for accelerating out past the limit line",
    table.concat(logs, " | "):find("Driver 7: [^|]*pit lane speeding") == nil)
end

-- 10c. contact (NCR Ch.12 App.7 1.8): car 4 runs into the back of car 3 and spins it
do
  local fwd = { x = 1, y = 0, z = 0 }
  cars[4].splinePosition = (cars[3].splinePosition - 3.8 / L) % 1
  cars[4].lapCount = cars[3].lapCount
  tick(1)
  cars[3].look, cars[3].velocity, cars[3].speedKmh = fwd, { x = 100 / 3.6, y = 0, z = 0 }, 100
  cars[4].look, cars[4].velocity, cars[4].speedKmh = fwd, { x = 125 / 3.6, y = 0, z = 0 }, 125
  cars[4].collidedWith = 4; _G.COLLIDE(4)
  cars[3].collidedWith = 5; _G.COLLIDE(3)                 -- AC reports it for both cars: one incident
  local n0 = #logs
  cars[3].look, cars[3].stopped = { x = 0, y = 0, z = 1 }, true   -- spun, stopped
  tick(math.ceil(6 / dt))                                         -- under investigation after 4 s
  cars[3].look, cars[3].stopped = fwd, false
  cars[3].collidedWith, cars[4].collidedWith = 0, 0
  check("contact: under investigation once the consequence is known",
    table.concat(logs, " | ", n0 + 1):find("Under investigation: incident Driver 3 / Driver 4") ~= nil)
  tick(math.ceil(8 / dt))                                         -- decided 12 s after the contact
  local log = table.concat(logs, " | ", n0 + 1)
  check("contact: car behind responsible, with reasons", log:find("Incident Driver 3 / Driver 4 %([^)]*%): Driver 4 responsible, penalty %- hit the car ahead") ~= nil,
    log:match("Incident Driver 3[^|]*"))
  check("contact: penalty applied by the stewards", log:find("Driver 4: %+%d+s time penalty %- causing a collision with Driver 3") ~= nil)
  local _, n = log:gsub("Incident Driver 3 / Driver 4 %(", "")
  check("contact: one incident, not two", n == 1, n)
end

-- 10d. pushed off (NCR App.7 1.6 "justifiable reason"): car 5 is hit and runs wide at once - not a breach
do
  tick(math.ceil(6 / dt))
  local n0 = #logs
  cars[6].collidedWith = 6; _G.COLLIDE(6)                 -- car 6 hit by car 5
  cars[6].wheelsOutside = 2; tick(10); cars[6].wheelsOutside = 0; tick(10)
  cars[6].collidedWith = 0
  local log = table.concat(logs, " | ", n0 + 1)
  check("pushed off: not a track-limits breach (justifiable, App.7 1.6)",
    log:find("Driver 6: off the track, pushed off by contact", 1, true) ~= nil and not log:find("Driver 6: track limits", 1, true),
    log:sub(1, 300))
end

-- developer mode: the testing tools (scenarios, Clerk calls) are hidden from a driver until it's switched on
do
  require("settings").set("developer", false)
  _G.SEEN_BUTTONS = {}; tick(1)
  check("developer mode off: no Clerk of the Course buttons", _G.SEEN_BUTTONS["Red flag"] == nil and _G.SEEN_BUTTONS["Code 60"] == nil)
  check("developer mode off: no test scenario buttons", _G.SEEN_BUTTONS["Rear contact"] == nil)
  require("settings").set("developer", true)
  _G.SEEN_BUTTONS = {}; tick(1)
  check("developer mode on: the testing tools are back", _G.SEEN_BUTTONS["Red flag"] == true and _G.SEEN_BUTTONS["Rear contact"] == true)
end

-- 10d. test scenarios (Settings > Testing): make incidents on demand
do
  local log = function() return table.concat(logs, " | ") end
  local n0 = #logs
  _G.press = "Slow car, 70 km/h (blue flags)"; tick(2)
  local slowed
  for i = 1, N - 1 do if cars[i].topCap and cars[i].topCap <= 70 then slowed = i end end
  check("scenario: slow car capped at 70 km/h", slowed ~= nil and log():find("slowed to 70") ~= nil)
  _G.press = "Clear scenarios"; tick(2)
  check("scenario: cleared, back to race pace", cars[slowed].topCap > 70)
  _G.press = "Stop a car on track (yellows, Safety Car)"; tick(math.ceil(8 / dt))
  local stopped
  for _, c in ipairs(calls) do if c[1] == "gentle" and c[3] == true then stopped = c[2] end end
  check("scenario: a car gently stopped on track", stopped ~= nil and cars[stopped].speedKmh == 0)
  local after = table.concat(logs, " | ", n0 + 1)
  check("scenario: the stopped car brings out the yellows", after:find("stopped/off at .- yellow flags") ~= nil)
  _G.press = "Rear contact"; tick(1)
  local setpos, setvel = false, false
  for _, c in ipairs(calls) do if c[1] == "setpos" then setpos = true elseif c[1] == "setvel" then setvel = true end end
  check("scenario: rear contact places a car with a closing speed", setpos and setvel and log():find("rear contact:") ~= nil)
  _G.press = "Clear scenarios"; tick(math.ceil(5 / dt))
  check("scenario: stopped car released", cars[stopped].gentle == nil)
end

-- 10e. driving standards without contact, through race control: car 5 reverses on the track (App.7 1.12)
do
  local n0 = #logs
  cars[5].stopped = true
  cars[5].velocity = { x = -2, y = 0, z = 0 }        -- rolling backwards, nose forwards
  tick(math.ceil(3 / dt))
  cars[5].velocity = { x = 120 / 3.6, y = 0, z = 0 }; cars[5].stopped = false
  check("conduct: reversing on the track -> warning from the stewards",
    table.concat(logs, " | ", n0 + 1):find("Driver 5: warning %- reversing on the track") ~= nil)
  tick(math.ceil(3 / dt))
end

-- 11. red flag (REGS 2.6, NCR App.6 Art.9): the Clerk of the Course stops the race; the field slows,
--     stops on the grid; Case B: AC relaunched with the order one lap before as the grid and the rest of
--     the distance (re-gridding a running session deadlocks in-game); the ledger and the void carry over
do
  _G.press = "Red flag"; tick(2)
  check("red: a Clerk call voids the race", table.concat(logs, " | "):find("RACE CONTROL TEST") ~= nil)
  local log = function() return table.concat(logs, " | ") end
  check("red: red flag shown", log():find("RED FLAG %- stopped by the Clerk") ~= nil)
  local r0 = #RESTARTS
  for _ = 1, 6000 do                                       -- slow lap to the grid (up to 300 s), not a fixed time
    tick(1)
    if #RESTARTS > r0 then break end
  end
  check("red B: AC relaunched for the restart (REGS 2.6.3)", #RESTARTS > r0 and log():find("Case B: part 1 counted") ~= nil,
    log():match("Case [^|]*"))
  local text = RESTARTS[#RESTARTS] or ""
  check("red B: the player's car is in the restart", text:find("[CAR_0]", 1, true) ~= nil)
  check("red B: the relaunch is a race over the rest of the distance", text:find("TYPE=3") ~= nil and text:find("LAPS=%d") ~= nil)
  FILES[ac.getFolder(ac.FolderID.ACDocuments) .. "/cfg/race.ini"] = text   -- what AC starts from
  for i = 0, N - 1 do local c = cars[i]; c.lapCount, c.isRaceFinished, c.stopped, c.parked, c.gentle = 0, false, false, false, nil end
  PRESTART = false; sim.isSessionStarted = true; T0 = t; SESSION_START(); tick(40)
  check("red B: part 2 picks up the carried ledger and the void", log():find("Case B restart: part 2") ~= nil
    and log():find("still void") ~= nil)
  local _, n = log():gsub("Lights out", "")
  check("red: the race restarted (lights out again)", n >= 2, n)
  local blocked, released = false, false
  for _, c in ipairs(calls) do if c[1] == "pitblock" then if c[2] then blocked = true else released = true end end end
  check("red: AC kept from sweeping held cars into the pits, then released at the restart", blocked and released)
  local kept = false
  for _, c in ipairs(calls) do if c[1] == "noretire" then kept = true end end
  check("red: held cars kept from retiring (physics.preventAIFromRetiring)", kept)
end

-- 11a. Code 60 (NCR App.8 Art.3), when the event uses it: the Clerk calls it; 15 s countdown, then the
--      whole field is capped at 60 km/h; a car going faster is penalised; prepare to go green, then green
do
  require("settings").set("neutralisation", "code60")
  local n0 = #logs
  _G.press = "Code 60"; tick(2)
  local log = function() return table.concat(logs, " | ", n0 + 1) end
  check("c60: called, countdown", log():find("CODE 60 in 15 s") ~= nil)
  tick(math.ceil(12 / dt))
  local early = 0
  for i = 1, N - 1 do if cars[i].topCap <= 60 then early = early + 1 end end
  check("c60: AI slowing from the 5-4-3-2-1 boards, before it's on", early >= N - 3, early)
  cars[7].stopped = true                     -- a car stopped on track while it's on (in-game this errored)
  tick(math.ceil(4 / dt))
  cars[7].stopped = false
  check("c60: active", log():find("CODE 60 %- 60 km/h") ~= nil)
  local capped = 0
  for i = 1, N - 1 do if cars[i].topCap <= 60 then capped = capped + 1 end end
  check("c60: AI capped at 60 km/h", capped >= N - 3, capped)
  tick(math.ceil(8 / dt))                    -- past the slow-down allowance (R.code60.slowDownS)
  check("c60: the player (still at 120) is penalised for speeding", log():find("Driver 0: %+10s time penalty %- over 60 km/h under Code 60") ~= nil)
  tick(math.ceil(45 / dt))
  check("c60: prepare to go green, then green", log():find("Prepare to go green") ~= nil and log():find("Green flag %- racing resumes") ~= nil)
  local released = true
  for i = 1, N - 1 do if cars[i].topCap <= 60 then released = false end end
  check("c60: caps released after the green", released)
  check("c60: no script errors (a stopped car under Code 60)", not log():find("RC error"))
  require("settings").set("neutralisation", "sc")
end

-- 11b. red flag on lap 1 by the Clerk: Case A (REGS 2.6.2, no contest) restarts the session through AC,
--      and the rerun is still void (a Clerk call voided the race)
do
  ac.tryToRestartSession = function() rec("restartSession"); return true end
  for i = 0, N - 1 do
    local c = cars[i]
    c.lapCount, c.isRaceFinished, c.stopped, c.parked, c.gentle = 0, false, false, false, nil
    c.isInPitlane, c.isInPit, c.isRetired, c.topCap = false, false, false, math.huge
    c.splinePosition = (0.99 - i * 0.004) % 1
  end
  PRESTART = false; sim.isSessionStarted = true; T0 = t; SESSION_START(); tick(20)
  local n0 = #logs
  _G.press = "Red flag"; tick(3200)
  local log = table.concat(logs, " | ", n0 + 1)
  check("red A: Case A on lap 1", log:find("Case A: no contest") ~= nil, log:match("Case [^|]*"))
  local asked = false
  for _, c in ipairs(calls) do if c[1] == "restartSession" then asked = true end end
  check("red A: AC asked to restart the session", asked)
  cars[3].wantsPit = true; physics.setAIStopCounter(4, 1e5)        -- orders left over from the stopped race
  SESSION_START()
  check("restart: no leftover pit request or parked car", not cars[3].wantsPit and not cars[4].parked)
  tick(2)
  cars[3].wantsPit = true                              -- AC's own decision, from the 1 litre it starts with
  tick(30)
  check("restart: AC's own pit decision is withdrawn", not cars[3].wantsPit)
  check("red A: the restarted race is still void",
    table.concat(logs, " | ", n0 + 1):find("the restarted race will not count") ~= nil)
  local frozen = 0
  for i = 0, N - 1 do if cars[i].gentle then frozen = frozen + 1 end end
  check("red A: nothing left held after AC's restart (in-game the field sat frozen)", frozen == 0, frozen)
  ac.tryToRestartSession = nil
end

-- race control switched off in Settings: the next session runs as plain AC, nothing of ours touches a car
do
  local SET = require("settings")
  check("AC's Session Over text: hidden, asked for once", BLOCKED == 1, BLOCKED)
  SET.set("raceControl", false)
  SESSION_START()
  local c0 = #calls
  tick(5)
  local touched = {}
  for k = c0 + 1, #calls do touched[#touched + 1] = calls[k][1] end
  check("race control off: no car touched in the next session", #touched == 0, table.concat(touched, ","))
  check("AC's Session Over text: back with race control off", BLOCKED == 0, BLOCKED)
  SET.set("raceControl", true)
  SESSION_START(); tick(1)
  check("AC's Session Over text: hidden again with it on", BLOCKED == 1, BLOCKED)
end

-- the Championship window (M5): a season with two rounds, every tab drawn
do
  local names = {}
  for i = 0, N - 1 do names[i + 1] = { name = "Driver " .. i, isPlayer = i == 0, masters = i == 3, rookie = i == 4 } end
  local rd = function(order, ev)
    local r = { event = ev, final = false, points = {}, dsq = {}, entrants = {}, pos = {} }
    for k, i in ipairs(order) do
      local n = "Driver " .. i
      r.points[n], r.entrants[n], r.pos[n] = math.max(0, 101 - k), true, k
    end
    return r
  end
  local season = { id = "2026", entries = names, event = 2, rounds = { rd({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 }, 1), rd({ 1, 0, 2, 3, 4, 5, 6, 7, 8, 9 }, 1) },
    penaltyPoints = { ["Driver 5"] = 2 }, finalEntrants = {}, ppEvent = { [1] = { ["Driver 5"] = 2 } },
    dsp = { yellow = {}, red = {}, suspended = {}, log = { { name = "Driver 0", event = 1, warning = "yellow", reason = "2 contact penalties" } } } }
  FILES[ac.getFolder(ac.FolderID.ACDocuments) .. "/brscc-race-control/seasons/active.json"] = JSON.stringify(season)
  _G.UI_LINES = {}
  os.time = (function(real) return function(...) return (real(...) or 0) + 10 end end)(os.time)   -- past the 2 s cache
  local ok, err = pcall(script.rcChampionship, 0)
  local txt = table.concat(_G.UI_LINES, " | ")
  check("championship window: draws without an error", ok, err)
  check("championship window: header with rounds and the next event", txt:find("2 of 20 rounds", 1, true) ~= nil, txt:sub(1, 200))
  check("championship window: the player's record", txt:find("P1 in the championship", 1, true) ~= nil, txt:sub(1, 400))
  check("championship window: a Yellow Warning on the record", txt:find("Yellow Warning", 1, true) ~= nil)
  check("championship window: Masters and Rookie tables", txt:find("Driver 3", 1, true) ~= nil and txt:find("Rookie Trophy", 1, true) ~= nil)
  clearDraws(); pcall(script.rcChampionship, 0)
  local d = table.concat(draws, " ")
  check("championship window: standings drawn in the HUD style (title row, a driver, the red rule)",
    d:find(">POINTS<", 1, true) ~= nil and d:find(">Driver 1<", 1, true) ~= nil and d:find("rgba%(204,17,43") ~= nil)
  if os.getenv("HUD_SNAPSHOTS") then drawsSVG(os.getenv("HUD_SNAPSHOTS") .. "/championship.svg", 900, 420) end
end

-- the start: a car still behind the line isn't lapping the one that has just crossed it
do
  sim.raceSessionType, session.type, sim.isSessionFinished = ac.SessionType.Race, ac.SessionType.Race, false
  for i = 0, N - 1 do
    local c = cars[i]
    c.isInPit, c.isInPitlane, c.isRetired, c.isRaceFinished, c.stopped, c.parked = false, false, false, false, false, false
    c.lapCount, c.splinePosition = 0, (0.004 - i * 0.008) % 1
  end
  sim.sessionTimeLeft = 600000
  SESSION_START(); script.rcUpdate(0.05); script.rcUpdate(0.05); clearDraws(); script.rcWinFlags()
  check("start: no blue flag from the cars still behind the line", not table.concat(draws, " "):find("BLUE", 1, true), table.concat(draws, " "):match(">BLUE[^<]*<"))
  sim.sessionTimeLeft = 0
end

-- a session's first message: on AC's bar only if our Messages panel turns out to be closed
do
  sim.raceSessionType, session.type = ac.SessionType.Practice, ac.SessionType.Practice
  local n0 = #messages
  SESSION_START(); script.rcUpdate(0.05); script.rcWinMessages()
  for _ = 1, 40 do script.rcUpdate(0.05); script.rcWinMessages() end
  check("first message: not on AC's bar with our panel open", #messages == n0, messages[#messages])
  n0 = #messages
  for _ = 1, 40 do script.rcUpdate(0.05) end                -- the panel isn't drawn: closed
  n0 = #messages
  SESSION_START()
  for _ = 1, 60 do script.rcUpdate(0.05) end
  check("first message: on AC's bar with our panel closed", #messages == n0 + 1 and messages[#messages]:find("Race control is on", 1, true) ~= nil, messages[#messages])
end

-- one design for every flag and board, at every circuit
do
  local H = require("hud_common")
  local function kit(f) local o = {}; for _, it in ipairs(H.kit(f)) do o[#o + 1] = it.board and "[" .. it.board .. "]" or it[1] end return table.concat(o, " ") end
  check("flags: double yellow is two flags", kit({ lamps = { "yellow", "yellow" } }) == "yellow yellow", kit({ lamps = { "yellow", "yellow" } }))
  check("flags: the Safety Car is a yellow flag and the SC board", kit({ lamps = { "yellow", "sc" } }) == "yellow [SC]", kit({ lamps = { "yellow", "sc" } }))
  check("flags: a car's number is a board, once", kit({ lamps = { "black", "number" }, number = "02" }) == "black [02]"
    and kit({ lamps = { "bw" }, number = "02" }) == "bw [02]")
  local flag, drawn, sizes = H.flag, {}, {}
  H.flag = function(kind, x, y, w, h, wave) sizes[w .. "x" .. h .. "@" .. y] = true; drawn[kind] = pcall(flag, kind, x, y, w, h, wave) end
  for _, k in ipairs({ "yellow", "green", "red", "blue", "white", "purple", "oil", "black", "bw", "mechanical", "chequered" }) do
    clearDraws()
    H.flagStation({ lamps = { k }, title = "X" }, 1)
    check("flags: " .. k .. " is drawn", drawn[k] == true and #draws > 12, #draws)
  end
  H.flag = flag
  local n = 0; for _ in pairs(sizes) do n = n + 1 end
  check("flags: all the same size on the same line", n == 1, n)
end

-- race control's own chequered flag and the cool-down lap (raceend.lua): AC's race runs 15 minutes past the real one
do
  local SET = require("settings")
  SET.set("standingStart", false)
  local INI = ac.getFolder(ac.FolderID.ACDocuments) .. "/cfg/race.ini"
  local before, wasTimed, wasLaps = FILES[INI], session.isTimedRace, session.laps
  FILES[INI] = "[SESSION_0]\nNAME=Race 1\nTYPE=3\nLAPS=0\nDURATION_MINUTES=35\nBRSCC_RACE_MINUTES=20\n"
  sim.raceSessionType, session.type, sim.isSessionFinished = ac.SessionType.Race, ac.SessionType.Race, false
  session.isTimedRace, session.laps = true, 0
  for i = 0, N - 1 do
    local c = cars[i]
    c.isInPit, c.isInPitlane, c.isRetired, c.isRaceFinished, c.stopped, c.parked, c.wantsPit = false, false, false, false, false, false, false
    c.lapCount, c.splinePosition = 5, (0.5 - i * 0.02) % 1
  end
  sim.sessionTimeLeft = 16 * 60000
  SESSION_START(); tick(3)
  local l0 = #logs
  local function text() return table.concat(logs, " | ", l0 + 1) end
  cars[1].lapCount = 6; tick(3)
  check("own flag: nobody finishes while there is race time left", not text():find("Chequered flag", 1, true))
  check("own flag: our clock, not AC's longer one", (function() clearDraws(); script.rcWinTiming(); return table.concat(draws, " "):find("1:00 LEFT", 1, true) or table.concat(draws, " "):find("0:5%d LEFT") end)() ~= nil,
    table.concat(draws, " "):match("[%d:]+ LEFT"))
  sim.sessionTimeLeft = 15 * 60000 - 500; tick(2)
  cars[0].lapCount = 6; tick(3)          -- the player, a lap down on nobody but not first to a new lap
  check("own flag: not before the leader is home", not text():find("Chequered flag", 1, true))
  cars[1].lapCount = 7; tick(3)          -- the leader
  cars[0].lapCount = 7; tick(3)
  check("own flag: the player finishes at the next crossing and is told about the cool-down lap",
    text():find("Chequered flag. Cool-down lap", 1, true) ~= nil, text():sub(-300))
  cars[1].isInPitlane, cars[1].isInPit, cars[1].speedKmh = true, true, 0; tick(3)
  check("own flag: a finished AI car stays in its box", cars[1].parked ~= nil)
  check("own flag: drew and ran without errors", _G.hudError == nil and #require("compat").errorOrder == 0, _G.hudError or table.concat(require("compat").errorOrder, " | "))
  FILES[INI], session.isTimedRace, session.laps, sim.sessionTimeLeft = before, wasTimed, wasLaps, 0
  for i = 0, N - 1 do cars[i].isInPit, cars[i].isInPitlane = false, false end
end

-- the season file is backed up on every save, and "Restore the previous save" puts the last one back
do
  local DOCS = ac.getFolder(ac.FolderID.ACDocuments)
  local SF = DOCS .. "/brscc-race-control/seasons/active.json"
  local HD = DOCS .. "/brscc-race-control/seasons/history"
  for k in pairs(FILES) do if k:sub(1, #HD) == HD then FILES[k] = nil end end
  FILES[SF] = JSON.stringify({ id = "2026", entries = { { name = "Driver 0", isPlayer = true } }, event = 2, rounds = {}, penaltyPoints = {},
    finalEntrants = {}, dsp = { yellow = {}, red = {}, suspended = {}, log = {} } })
  local before = FILES[SF]
  -- a meeting hand-off saves the season: simulate one save through the app's own path (the restore button)
  _G.UI_LINES = {}
  _G.press = "Restore the previous save"; pcall(script.rcChampionship, 0)
  _G.press = "Click again: restore the previous save"; pcall(script.rcChampionship, 0)
  local txt = table.concat(_G.UI_LINES, " | ")
  check("season restore: with no backup it says so, and the season is untouched", txt:find("No earlier save", 1, true) ~= nil and FILES[SF] == before, txt:sub(1, 160))
  FILES[HD .. "/20260101_000000.json"] = "OLD"
  _G.press = "Restore the previous save"; pcall(script.rcChampionship, 0)
  _G.press = "Click again: restore the previous save"; pcall(script.rcChampionship, 0)
  check("season restore: reject malformed backup without deleting it", FILES[SF] == before and FILES[HD .. "/20260101_000000.json"] == "OLD")
  local previous = JSON.stringify(require("season").new("earlier", {}))
  FILES[HD .. "/20260101_000000.json"] = previous
  _G.press = "Restore the previous save"; pcall(script.rcChampionship, 0)
  _G.press = "Click again: restore the previous save"; pcall(script.rcChampionship, 0)
  check("season restore: the newest backup becomes the season", FILES[SF] == previous and FILES[HD .. "/20260101_000000.json"] == nil)
  FILES[SF] = nil
end

-- Settings > Display > "Preview every signal": the flag panel runs through every signal, then stops
do
  _G.press = "Show me every flag and board (about 50 seconds)"; script.rcSettings(0)
  local seen = {}
  for _ = 1, math.ceil(52 / dt) do
    tick(1)
    local d = table.concat(draws, " ")
    for _, w in ipairs({ "DOUBLE YELLOW", "SAFETY CAR", "RED FLAG", "BLACK / WHITE", "FINISHED", "30 SEC" }) do
      if d:find(w, 1, true) then seen[w] = true end
    end
  end
  local missing = {}
  for _, w in ipairs({ "DOUBLE YELLOW", "SAFETY CAR", "RED FLAG", "BLACK / WHITE", "FINISHED", "30 SEC" }) do
    if not seen[w] then missing[#missing + 1] = w end
  end
  check("signal preview: every signal drawn in turn", #missing == 0, table.concat(missing, ","))
  tick(math.ceil(2 / dt))
  check("signal preview: ends by itself", not table.concat(draws, " "):find("Signal preview", 1, true))
  check("signal preview: no HUD error", _G.hudError == nil, _G.hudError)
end

-- the BRSCC Race Weekend mode (CM Quick Drive): its script sets '.brscc.mode'; a race launched in it, with no
-- meeting running, becomes a meeting and goes to qualifying first. A plain race is left alone.
do
  local DOCS = ac.getFolder(ac.FolderID.ACDocuments)
  local function fresh(mode)
    FILES[DOCS .. "/brscc-race-control/meetings/active.json"] = nil
    FILES[DOCS .. "/brscc-race-control/seasons/active.json"] = nil
    _G.STORE = { [".brscc.mode"] = mode }
    sim.raceSessionType, session.type, sim.isSessionFinished, sim.isSessionStarted = ac.SessionType.Race, ac.SessionType.Race, false, false
    local r0 = #RESTARTS
    SESSION_START(); tick(3)
    return #RESTARTS > r0 and RESTARTS[#RESTARTS] or nil
  end
  local plain = fresh(nil)
  check("mode: a plain race (no mode) is not turned into a meeting", plain == nil, plain and plain:sub(1, 80))
  local text = fresh("weekend")
  check("mode: a race in the BRSCC Race Weekend mode goes to qualifying", text ~= nil and text:find("NAME=Qualifying", 1, true) ~= nil,
    text and text:sub(1, 120))
  _G.STORE, sim.isSessionStarted = {}, true
end

-- Both right and left information panels respect the same mode, even while paused.
do
  local cfg = require("settings")
  local mode = cfg.get("hudMode")
  cfg.set("hudMode", "practice")
  clearDraws()
  script.rcWinTiming()
  local left = table.concat(draws)
  clearDraws()
  script.rcWinStrip()
  local right = table.concat(draws)
  check("A2: lap times live in the sector window", right:find(">LAST<") and right:find(">BEST<") and not left:find(">LAST<"))
  cfg.set("hudMode", "race")
  clearDraws()
  script.rcWinTiming()
  script.rcWinStrip()
  script.rcWinRecord()
  script.rcWinMessages()
  check("A2: changing to Race hides full information immediately", #draws == 0)
  cfg.set("hudMode", mode)
end

-- HUD preview: every panel in Arrange mode (sample content), as laid out on a 1920x1080 screen
if SNAP then
  _G.tickBox = "Show sample content in every panel, while I move them"; script.rcSettings(0)
  tick(80)                                    -- let the boards finish dropping in
  FRAME = 19; clearDraws(); drawWindows(); drawsSVG(SNAP .. "/arrange_all.svg", 1920, 1080)
  _G.tickBox = "Show sample content in every panel, while I move them"; script.rcSettings(0)
end

-- Run the actual app with a named SC, including the gap between release and pit exit.
do
  local set = require("settings")
  local docs = ac.getFolder(ac.FolderID.ACDocuments)
  local root = docs .. "/brscc-race-control/"
  FILES[root .. "meetings/active.json"] = nil
  FILES[root .. "seasons/active.json"] = nil
  local function reset()
    set.set("developer", true); set.set("hudMode", "race"); set.set("neutralisation", "sc")
    sim.isSessionStarted, sim.isSessionFinished, sim.raceSessionType = true, false, 3
    session.type, session.laps, session.isTimedRace = 3, 10, false
    T0 = t
    for i=0,N-1 do
      local c = cars[i]
      c.lapCount, c.splinePosition, c.baseKmh, c.topCap = 0, .5 - .03 * i, 140, math.huge
      c.isInPit, c.isInPitlane, c.isRetired, c.isRaceFinished = false, false, false, false
      c.stopped, c.gentle, c.parked, c.wheelsOutside = false, false, false, 0
    end
    SESSION_START(); tick(2)
  end
  local oldName = ac.getDriverName
  ac.getDriverName = function(i) return i == N-1 and "Safety Car" or oldName(i) end
  reset()
  local sc = cars[N-1]
  check("SC controller requests staging pit stop", sc.wantsPit)
  sc.isInPit, sc.isInPitlane, sc.stopped = true, true, true
  tick(2)
  sc.isInPit, sc.stopped, sc.baseKmh = false, false, 25
  tick(2)
  sc.splinePosition = cars[0].splinePosition + .025
  _G.press = "Deploy the Safety Car"; tick(2)
  check("SC approach: AI protected before pit exit", cars[1].topCap <= require("rules").sc.boardKmh)
  tick(20)
  clearDraws(); script.rcWinFlags()
  check("SC board in live Race HUD", table.concat(draws):find("SAFETY CAR",1,true) ~= nil)
  sc.isInPitlane, sc.baseKmh = false, 95
  tick(5)
  _G.press = "Safety Car in this lap"; tick(2)
  check("moving SC accepts pit request", sc.wantsPit)
  ac.getDriverName = oldName
  reset()
  for lap=1,8 do
    for i=0,N-1 do cars[i].lapCount = lap end
    tick(1)
  end
  local start = #calls
  for i=0,N-1 do cars[i].splinePosition = .5 - .02 * i end           -- mid-lap when the red comes out
  local logged = #logs
  _G.press = "Red flag"; tick(3)
  check("red flag: nothing decided before the field is back at the grid (REGS 2.6.1)",
    not table.concat(logs, " | ", logged + 1):find("Case %u:"))
  for i=0,N-1 do cars[i].lapCount = 9 end                            -- back over the line: this lap doesn't count
  tick(30)
  local report
  for k=start+1,#calls do
    local c = calls[k]
    if c[1]=="save" and c[2]:match("%.txt$") then report=c[3] end
  end
  check("Case C uses lap 7 without a normal finisher",report and report:find("Driver 0%s+7%s+%d+:%d+") ~= nil, report and report:sub(1,350))
  clearDraws(); script.rcWinFlags()
  check("red flag in live Race HUD",table.concat(draws):find("RED FLAG",1,true) ~= nil)
  -- a car that retires after 9 laps is listed behind a lapped finisher on 8
  reset()
  for i = 0, N - 1 do cars[i].lapCount = 7 end
  tick(1)
  cars[4].lapCount = 9; tick(1)
  cars[4].isRetired, cars[4].stopped = true, true; tick(5)
  for i = 0, N - 1 do if i ~= 4 then cars[i].lapCount, cars[i].isRaceFinished = i == 5 and 8 or 10, true end end
  start = #calls; tick(5)
  report = nil
  for k = start + 1, #calls do local c = calls[k]; if c[1] == "save" and c[2]:match("%.txt$") then report = c[3] end end
  local pRet, pLap = report and report:find("Driver 4 "), report and report:find("Driver 5 ")
  check("results: a retirement goes behind the finishers", pRet and pLap and pRet > pLap, report and report:sub(1, 900))
  -- a timed race the leader's extra lap doesn't decide (NCR App.9 1.12): everyone is on lap 7
  reset()
  session.isTimedRace, session.laps = true, 0
  for i = 0, N - 1 do cars[i].lapCount = 6 end
  tick(2)
  cars[0].lapCount = 7; tick(100)
  for i = 1, N - 1 do cars[i].lapCount, cars[i].isRaceFinished = 7, true end
  tick(20)
  start = #calls
  cars[0].lapCount, cars[0].isRaceFinished = 8, true; tick(5)
  report = nil
  for k = start + 1, #calls do local c = calls[k]; if c[1] == "save" and c[2]:match("%.txt$") then report = c[3] end end
  check("timed race: the leader's extra lap doesn't count", report and report:find("1    #%d+%s+Driver 0%s+7 ") ~= nil, report and report:sub(1, 700))
  session.isTimedRace, session.laps = false, 10
  -- AC flags car 3 a frame before it counts the lap: the lap still counts, and it isn't "crossing the line again"
  reset()
  for i = 0, N - 1 do cars[i].lapCount = 9 end
  tick(30)
  for i = 0, N - 1 do cars[i].isRaceFinished = true; if i ~= 3 then cars[i].lapCount = 10 end end
  local nl = #logs
  start = #calls
  tick(1); cars[3].lapCount = 10; tick(30)
  report = nil
  for k = start + 1, #calls do local c = calls[k]; if c[1] == "save" and c[2]:match("%.txt$") then report = c[3] end end
  check("finish: the last lap counts when AC flags the car first", report and report:find("Driver 3%s+10 ") ~= nil, report and report:sub(1, 900))
  check("finish: no penalty for crossing again", not table.concat(logs, " | ", nl + 1):find("Driver 3: %+"))
  -- a place given back under yellow (seen in-game, Cadwell: both crept round at 30 km/h, neither able to pass)
  reset()
  do
    local n1 = #logs
    for i = 0, N - 1 do cars[i].splinePosition, cars[i].baseKmh = (0.9 - 0.05 * i) % 1, 120 end
    cars[9].splinePosition, cars[9].stopped = 0.60, true
    tick(math.ceil(3 / dt))                                  -- car 9 stopped on track: yellow around 0.60
    cars[3].splinePosition, cars[2].splinePosition = 0.53, 0.529
    cars[2].stopped, cars[3].stopped = false, false
    tick(1)
    cars[2].splinePosition = cars[3].splinePosition + 6 / L  -- car 2 goes by
    tick(4)
    local function log() return table.concat(logs, " | ", n1 + 1) end
    check("give back: the pass under yellow is called", log():find("Driver 2 passed Driver 3 under yellow") ~= nil, log():sub(-300))
    check("give back: the car giving it back isn't slow enough to be a hazard", cars[2].topCap >= 50 and cars[2].topCap < 120, cars[2].topCap)
    -- past the stopped car (both are held to 50 km/h beside it, R.aiYellow.nearIncidentKmh) the other one goes by
    tick(math.ceil(18 / dt))
    check("give back: done once clear of the incident", log():find("Driver 2 gave the place back to Driver 3") ~= nil, log():sub(-300))
    cars[9].stopped = false
  end
  -- track limits by situation: where the circuit's own line runs two wheels wide, that's allowed, and no more
  USE({ 0.50 * L, 0.54 * L, 2 })
  set.set("trackLimitWheels", 1); set.set("trackLimitMode", "situation")   -- (the settings page was clicked through earlier)
  reset()
  do
    for i = 0, N - 1 do cars[i].splinePosition = (0.9 - 0.02 * i) % 1 end
    tick(math.ceil(8 / dt))
    local function wide(i, at, w)
      local n1 = #logs
      cars[i].splinePosition = at
      cars[i].wheelsOutside = w[1]; tick(10)
      if w[2] then cars[i].wheelsOutside = w[2]; tick(3) end
      cars[i].wheelsOutside = 0; tick(5)
      return table.concat(logs, " | ", n1 + 1)
    end
    local a = wide(4, 0.505, { 2 })
    check("track limits: the circuit's own line is allowed", not a:find("Driver 4: track limits", 1, true), a:sub(-300))
    local b = wide(5, 0.505, { 2, 4 })
    check("track limits: further out than the line isn't", b:find("Driver 5: track limits", 1, true) ~= nil, b:sub(-300))
    local w0 = cars[0].wheels; cars[0].wheels = nil          -- (per-wheel surfaces from an earlier section)
    local c = wide(0, 0.70, { 1 })
    cars[0].wheels = w0
    check("track limits: nor anywhere else, player included", c:find("Driver 0: track limits", 1, true) ~= nil, c:sub(-300))
  end
  USE()
  -- a banned player: the season offers to run the event without them, and moves on
  do
    local SF = root .. "seasons/active.json"
    local ents = {}
    for i = 0, N - 1 do ents[i + 1] = { name = ac.getDriverName(i), isPlayer = i == 0, keys = {} } end
    local s = require("season").new("2026", ents)
    s.event, s.penaltyPoints[ents[1].name], s.ppEvent = 2, 12, { { [ents[1].name] = 12 } }
    FILES[SF] = JSON.stringify(s)
    reset()
    _G.press = "Sit out this event: the others race it without you"; tick(2)
    local after = JSON.parse(FILES[SF])
    check("season: a banned player can sit the event out", after.event == 3, after.event)
    _G.SEEN_BUTTONS = {}; tick(2)
    check("season: the next event is offered after the ban", _G.SEEN_BUTTONS["Start championship event: Donington Park National"] == true)
    FILES[SF] = nil
  end
  check("no guarded failures in controller runs", #require("compat").errorOrder == 0, table.concat(require("compat").errorOrder, " | "))
end

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
