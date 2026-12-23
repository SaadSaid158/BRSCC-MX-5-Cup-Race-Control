-- lightbar.lua: the roof light bar of our own Safety Car (the Jaguar, a separate download). NCR App.8: lights flashing
-- when it is ordered out (2.2, 2.3), off to show it comes in at the end of the lap (2.10). The eight lenses are the
-- car's meshes SC_LIGHT_01..08, on any car, AI included. M.lit is pure; the rest is CSP-facing.
local CX = require("compat")
local M = {}

M.LENSES = 8
M.periodS = 0.8                                         -- OURS: one full cycle, as in the car's own config
M.flashes = { { 0.01, 0.10 }, { 0.17, 0.265 } }         -- OURS: a double flash, one half of the bar and then the other
M.color = { 12, 1.7, 0 }                                -- OURS: amber lit up in daylight; more green turns yellow in AC

-- Is lens k (1..8, right to left in the car's space) lit at time t?
function M.lit(k, t)
  local p = (t - (k > M.LENSES / 2 and M.periodS / 2 or 0)) % M.periodS
  for _, f in ipairs(M.flashes) do
    if p >= f[1] and p < f[2] then return true end
  end
  return false
end

local bars = {}             -- car index -> { [k] = scene reference, state = { [k] = bool } } or false (no light bar)

local function find(i)
  if not (ac.findNodes and rgb) then return false end
  local root, b = ac.findNodes("carRoot:" .. i), { state = {} }
  for k = 1, M.LENSES do
    b[k] = root:findMeshes(("SC_LIGHT_%02d"):format(k))
    if b[k]:empty() then return false end
  end
  ac.log("BRSCC RC: Safety Car light bar found (car " .. i .. ")")
  return b
end

-- Every frame, for the Safety Car. Returns false if this car has no light bar of ours.
function M.update(i, on, t)
  if bars[i] == nil then
    bars[i] = false
    CX.guard("lightbarFind", function() bars[i] = find(i) end)
  end
  local b = bars[i]
  if not b then return false end
  CX.guard("lightbar", function()
    for k = 1, M.LENSES do
      local lit = on and M.lit(k, t) or false
      if lit ~= b.state[k] then
        b[k]:setMaterialProperty("ksEmissive", lit and rgb(M.color[1], M.color[2], M.color[3]) or rgb(0, 0, 0))
        b.state[k] = lit
      end
    end
  end)
  return true
end

return M
