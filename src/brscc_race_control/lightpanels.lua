-- lightpanels.lua: circuits with marshal light panels, and how a signal looks there. Pure logic, no CSP API.
--
-- NCR 2027 Ch.12 App.8 (paraphrased, ebook pp.407-410): where light panels are working their signals take
-- priority, flags may back them up (1.1); a waved signal may be a flashing panel instead of a waved flag (1.7);
-- Race Control runs the red and Safety Car signals on every panel at once (1.6, 2.4); marshals still show yellow
-- flags to pinpoint the incident (1.6, 1.8).
-- Which circuits: R.calendar[i].lightPanels, from the 2022 Motorsport UK / BMT rollout to FIA Grade 3+ circuits.
local R = require("rules")

local M = {}

-- Signals a panel can show (the rest are boards held up at the line: black, black/white, mechanical, numbers,
-- the chequered flag).
local ON_PANEL = { yellow = true, green = true, red = true, purple = true, oil = true, blue = true, white = true, sc = true }

function M.at(trackId)
  for _, ev in ipairs(R.calendar) do
    if ev.track == trackId then return ev.lightPanels == true end
  end
  return false   -- OURS: a circuit off the calendar is run with flags only
end

-- f: a flag-station signal { lamps = {...}, post, ... } -> the same signal as shown at a light-panel circuit:
-- each panel signal once, as "lp_<kind>", then the marshal's yellow flag(s) at the incident post.
function M.signal(f)
  if not f or not f.lamps then return f end
  local lamps, seen, yellows = {}, {}, 0
  for _, k in ipairs(f.lamps) do
    if ON_PANEL[k] then
      if not seen[k] then seen[k] = true; lamps[#lamps + 1] = "lp_" .. k end
      if k == "yellow" then yellows = yellows + 1 end
    else
      lamps[#lamps + 1] = k
    end
  end
  if f.post then for _ = 1, yellows do lamps[#lamps + 1] = "yellow" end end   -- 1.6: the flag marks the spot
  local out = {}
  for key, val in pairs(f) do out[key] = val end
  out.lamps = lamps
  return out
end

return M
