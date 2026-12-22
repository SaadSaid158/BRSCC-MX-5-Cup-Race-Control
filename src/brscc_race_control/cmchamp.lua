-- cmchamp.lua: the 2026 season as a Content Manager championship (Drive > Championships). Pure logic, no CSP API.
--
-- CM's format (read from its source, gro-ove/actools, UserChampionshipObject / Round / Driver / Rules; seen working
-- in-game 2026-12-10): Documents/Assetto Corsa/champs/<id>.champ, JSON with
--   name, description, author, version, maxCars,
--   rules = { practice = min, qualifying = min, points = {...}, penalties = bool, jumpstart = 0 none | 1 | 2 },
--   opponents = { { name = "PLAYER", car, skin }, { name, car, skin, nationality, aiLevel, aiAggression }, ... },
--   rounds = { { track = "<folder>-<layout>" (CM's Kunos id), laps, weather = index, surface = index }, ... }
-- A wrong type anywhere and CM throws, falls back to defaults and SAVES them over the file (seen). A round whose
-- track isn't installed is dropped by CM, so only installed rounds go in; our app matches a launched round to its
-- calendar event by track, never by CM's round index.
--
-- CM launches a round as ONE AC launch (qualifying + race); our app relaunches AC for its own sessions, which CM
-- treats as the same game carrying on, and scores the round only when AC finally closes (seen 2026-12-10).
-- CM's own points are all zero: the official standings are ours (drops, penalty points, stewards' decisions).
local R = require("rules")

local M = {}

M.FILE_ID = "brscc_mx5_2026"

-- CM's weather index = the position of the weather folder in the sorted list of installed weathers (0-based).
function M.weatherIndex(weatherIds, want)
  local list = {}
  for _, w in ipairs(weatherIds or {}) do list[#list + 1] = w end
  table.sort(list)
  for i, w in ipairs(list) do if w == want then return i - 1 end end
  return 0
end

-- season: season.lua table (entries with keys from race.ini). installed: set of CM track ids present.
-- weatherIds: installed weather folder names. -> the .champ table, and the calendar events it left out.
function M.build(season, installed, weatherIds)
  local C = R.championship
  local opp = {}
  for _, e in ipairs(season.entries) do
    local k = e.keys or {}
    if e.isPlayer then
      table.insert(opp, 1, { name = "PLAYER", car = C.car, skin = k.SKIN or "" })
    else
      opp[#opp + 1] = { name = e.name, car = C.car, skin = k.SKIN or "", nationality = k.NATION_CODE,
        aiLevel = tonumber(k.AI_LEVEL) or C.aiLevel, aiAggression = tonumber(k.AI_AGGRESSION) or C.aiAggression }
    end
  end
  local rounds, missing = {}, {}
  for i, ev in ipairs(R.calendar) do
    if ev.cm and installed[ev.cm] then
      local cond = R.conditions and R.conditions[i]
      rounds[#rounds + 1] = { track = ev.cm, laps = C.raceLaps, weather = M.weatherIndex(weatherIds, cond and cond.weather or C.weather),
        surface = C.surface }
    else
      missing[#missing + 1] = i
    end
  end
  local lines = {}
  for i, ev in ipairs(R.calendar) do
    lines[#lines + 1] = ("Round %d: %s, %s (%d races)%s"):format(i, ev.name, ev.date, ev.races,
      (ev.cm and installed[ev.cm]) and "" or " - track not installed")
  end
  local champ = {
    name = C.name,
    description = "The 2026 BRSCC Mazda MX-5 Championship, raced to the 2026 regulations and the Motorsport UK NCR. "
      .. "Each round is a full meeting: qualifying, then the races, run by BRSCC Race Control. "
      .. "Official standings (drops, penalty points, stewards' decisions): the BRSCC Championship window in-game "
      .. "and the championship page. Content Manager's own points are left at zero.\n\n" .. table.concat(lines, "\n"),
    author = "BRSCC Race Control", version = "2026",
    maxCars = #opp,
    -- CM's launch is only the ticket: a race, which race control turns into our qualifying before the start (a CM
    -- qualifying would roll into CM's own race afterwards, with AC's grid, not ours)
    -- AC's own penalties off: the stewards judge track limits, jump starts and contact, the same for every driver
    rules = { practice = 0, qualifying = 0, points = { 0 }, penalties = false, jumpstart = 0 },
    opponents = opp,
    rounds = rounds,
  }
  return champ, missing
end

-- CM's own place in the championship: Documents/Assetto Corsa/launcherdata/filestore/champs.ini, section
-- [BRSCC_MX5_2026], EVENT = rounds done and EVENT0, EVENT1 ... = the player's place in each (seen 2026-12-22). CM
-- only counts a round when AC is left through its own results screen, so it fell behind the season after one was
-- closed another way, and it can't know about a round sat out. installed: as M.build (its rounds are only those).
-- text: the file now. -> the file with the season's progress in it; everything else is left as it is. CM reads it
-- when it starts.
function M.syncProgress(text, season, installed)
  local done, lines, player = 0, {}, nil
  for _, e in ipairs(season.entries) do if e.isPlayer then player = e.name end end
  for i, ev in ipairs(R.calendar) do
    if ev.cm and installed[ev.cm] and i < season.event then
      local place = 0
      for _, rd in pairs(season.rounds) do
        local p = rd.event == i and rd.pos and rd.pos[player]
        if p and (place == 0 or p < place) then place = p end          -- the best of the event's races
      end
      lines[#lines + 1] = ("EVENT%d=%d"):format(done, place)
      done = done + 1
    end
  end
  local name = M.FILE_ID:upper()
  local out, skipping = {}, false
  for line in ((text or ""):gsub("\r\n", "\n"):gsub("%s*$", "") .. "\n"):gmatch("(.-)\n") do
    local sec = line:match("^%s*%[(.-)%]")
    if sec then skipping = sec:upper() == name end
    if not skipping then out[#out + 1] = line end
  end
  while #out > 0 and out[#out] == "" do out[#out] = nil end
  if #out > 0 then out[#out + 1] = "" end
  out[#out + 1] = "[" .. name .. "]"
  out[#out + 1] = "EVENT=" .. done
  out[#out + 1] = "POINTS=0"
  for _, l in ipairs(lines) do out[#out + 1] = l end
  return table.concat(out, "\r\n") .. "\r\n"
end

return M
