-- sccar.lua: which car is the Safety Car. Pure logic, no CSP API.
--
-- The BRSCC Safety Car is a Jaguar XF Sportbrake (runyourfleet, confirmed 2025). Our XF is a separate optional
-- download (its own zip, never in the repo or the main release). The Kunos BMW 1M ships with Assetto Corsa, so it
-- is always the fallback: if the XF isn't installed, or is ever withdrawn, every meeting still gets a Safety Car.
local M = {}

-- In order of preference for "auto".
M.CARS = {
  { model = "brscc_jaguar_xf_sportbrake_sc", name = "Jaguar XF Sportbrake (the BRSCC Safety Car; separate download)" },
  { model = "bmw_1m", name = "BMW 1M (comes with Assetto Corsa)" },
}
M.FALLBACK = "bmw_1m"

-- choice: "auto" or a model folder name. installed: function(model) -> bool.
-- -> the model to enter, and whether the driver's choice had to be overridden (not installed)
function M.pick(choice, installed)
  if choice and choice ~= "auto" then
    if installed(choice) then return choice, false end
  end
  for _, c in ipairs(M.CARS) do
    if installed(c.model) then return c.model, choice ~= nil and choice ~= "auto" end
  end
  return M.FALLBACK, choice ~= nil and choice ~= "auto"
end

return M
