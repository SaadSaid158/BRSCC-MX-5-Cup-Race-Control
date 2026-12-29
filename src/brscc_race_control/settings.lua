-- settings.lua: persistent user settings (CSP ac.storage), applied on top of rules.lua.
-- Rule values that come straight from the regs/NCR are NOT exposed here; only our own
-- tuning choices (marked OURS in rules.lua) and display preferences are.
local R = require("rules")

local M = {}

M.defaults = {
  raceControl = true,
  developer = false,          -- Settings > Display: shows the testing tools (test driver, scenarios, Clerk calls, AI tuning)         -- off = plain AC sessions (no HUD, stewards or overrides); applied at the next session start
  hudMode = "practice",       -- "practice" = full information (mock-ups), "race" = realistic
  hudScale = 1.0,
  sounds = true,              -- a chime with each race control message to the player
  autoStart = true,           -- Settings > Display: after our own relaunch, race control presses Drive (ac.tryToStart)
  reduceMotion = false,       -- Settings > Display: every HUD animation at its end state at once
  neutralisation = "sc",      -- "sc" (REGS 2.12), or "code60" / "fcy" when the event's Final Instructions allow
  standingStart = true,       -- REGS 2.5: the boards and jump-start check on AC's own grid start
  coolDownLap = true,         -- REGS 2.8: race control waves the flag itself and you drive back in (AC's own clock runs long)
  testDriver = false,         -- Settings > Testing: the AI drives the player car (remembered; warned every session)
  playerMasters = false,      -- REGS 1.4.1: the player scores in the Masters Trophy (45+)
  playerRookie = false,       -- REGS 1.4.1: the player scores in the Rookie Trophy (< 4 circuit races)
  testDriverGrid = 2,         -- test meetings only: the test driver's race grid slot (0 = where it qualified)
  testFieldPace = 0.85,       -- the other AI's level while the test driver is on (never raised); a testing aid
  testDriverPace = 1,         -- the test driver's AI level, 0.8-1 (1 = AC's 100%; over 1 the AI stalled in-game); a testing aid
  scCarModel = "auto",        -- Settings > Rules: "auto" (the XF if installed, else the BMW 1M) or a car folder (sccar.lua)
  layoutApplied = false,      -- the default panel layout has been placed once (first launch)
  postsSource = "auto",       -- "auto" = recorded map if one exists, else from geometry; "even"
  trackLimitWheels = 1,       -- NCR App.7 1.6b reading: any wheel beyond (1). 4 = AC's own cut rule
  trackLimitMinS = 0.3,
  trackLimitMode = "situation", -- where the mod's own line runs wide: "situation" | "lenient" | "strict" (tlzones.lua)
  aiPitGuard = true,
  aiSingleFactor = 0.85,
  aiDoubleMaxKmh = 100,
}

local store
function M.load()
  if ac and ac.storage and not M.memoryOnly then
    store = ac.storage(M.defaults, "brscc_rc_")
  else
    store = {}
    for k, v in pairs(M.defaults) do store[k] = v end
  end
  M.apply()
  return store
end

function M.get(k) return store[k] end

function M.set(k, v)
  if store[k] ~= v then
    store[k] = v
    M.apply()
    return true
  end
  return false
end

-- Push settings into the shared rules table (modules read R at call time).
function M.apply()
  R.trackLimitWheels = math.max(1, math.min(4, math.floor(store.trackLimitWheels + 0.5)))
  R.trackLimitMinS = store.trackLimitMinS
  R.aiPitGuard = store.aiPitGuard and true or false
  R.aiYellow.singleFactor = store.aiSingleFactor
  R.aiYellow.doubleMaxKmh = store.aiDoubleMaxKmh
end

return M
