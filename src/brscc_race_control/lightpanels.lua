-- lightpanels.lua: which circuits have marshal light panels. Pure logic, no CSP API.
--
-- NCR 2027 Ch.12 App.8 (paraphrased, ebook pp.407-410): where light panels are working their signals take
-- priority and flags may back them up (1.1). The driver briefing says so; the HUD shows every signal as a flag or a
-- board, one design at every circuit (Saad, 2026-12-29).
-- Which circuits: R.calendar[i].lightPanels, from the 2022 Motorsport UK / BMT rollout to FIA Grade 3+ circuits.
local R = require("rules")

local M = {}

function M.at(trackId)
  for _, ev in ipairs(R.calendar) do
    if ev.track == trackId then return ev.lightPanels == true end
  end
  return false   -- OURS: a circuit off the calendar is run with flags only
end

return M
