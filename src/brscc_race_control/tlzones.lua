-- tlzones.lua: track-limit spots that are really the racing line. Pure logic, no CSP API.
--
-- Some track mods' AI lines run a wheel or two over grass or a run-off at one corner, lap after lap (seen at
-- Snetterton 2026-12-13: 16 of 17 strikes at Turn 2, nearly every car). Penalising that punishes the mod, not the
-- driving. OURS: once R.tlZones.carsToLearn different cars breach at the same spot, the spot counts as track (like a
-- kerb) for everyone, the player included, from then on; the spots are saved per circuit so the next session starts
-- with them. A breach before the spot was learnt stands (judged at the time, on what was known).
local R = require("rules")

local M = {}

-- saved: { { from = m, to = m }, ... } metres from the line, or nil
function M.new(saved)
  return { zones = saved or {}, seen = {} }
end

local function bucket(m) return math.floor(m / R.tlZones.bucketM) end

-- Is this point (metres past the line) inside a learnt spot?
function M.exempt(z, m)
  for _, s in ipairs(z.zones) do
    if m >= s.from - R.tlZones.marginM and m <= s.to + R.tlZones.marginM then return true end
  end
  return false
end

-- A car breached at m. -> the new spot { from, to } when this breach makes the spot a racing-line spot, else nil.
function M.note(z, car, m)
  if M.exempt(z, m) then return nil end
  local b = bucket(m)
  local cars = {}
  for k = b - 1, b + 1 do                     -- neighbouring buckets count together: the same corner
    for c in pairs(z.seen[k] or {}) do cars[c] = true end
  end
  z.seen[b] = z.seen[b] or {}
  z.seen[b][car] = true
  cars[car] = true
  local n = 0
  for _ in pairs(cars) do n = n + 1 end
  if n < R.tlZones.carsToLearn then return nil end
  local from, to = (b - 1) * R.tlZones.bucketM, (b + 2) * R.tlZones.bucketM
  local spot = { from = from, to = to }
  z.zones[#z.zones + 1] = spot
  return spot
end

return M
