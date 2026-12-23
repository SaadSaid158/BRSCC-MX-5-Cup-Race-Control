-- tlzones.lua: where this circuit's own line runs wide of the track. Pure logic, no CSP API.
--
-- Settings > Rules > Track limits (all OURS; the regs have no such case):
--   "situation" (default): the first half of this file. How often, and how far, the AI cars run wide at each point of
--      the lap. Only where they do it regularly is it the mod's line, and only as far out as they usually go; anywhere
--      else, or further out, is a breach like any other. It covers a limited share of the lap, follows the AI if it
--      stops doing it, and never learns from the player.
--   "lenient": M.new / M.exempt / M.note, the rule until v0.6.18: three cars once, and the spot is track for good. A
--      season taught it 40% of Cadwell (2026-12-22), hence the new default.
--   "strict": no allowance anywhere.
-- Some track mods' AI lines run a wheel or two over grass or a run-off at one corner, lap after lap (seen at
-- Snetterton 2026-12-13: 16 of 17 strikes at Turn 2, nearly every car). Penalising that punishes the mod, not the
-- driving. OURS: once R.tlZones.carsToLearn different cars breach at the same spot, the spot counts as track (like a
-- kerb) for everyone, the player included, from then on; the spots are saved per circuit so the next session starts
-- with them. A breach before the spot was learnt stands (judged at the time, on what was known).
local R = require("rules")

local M = {}

-- ── how the field uses the circuit ("situation") ───────────────────────────────────────────────────────────────
-- buckets[k] = { p = passes, [1..4] = passes that ran that many wheels wide }; cars: the AI cars seen this session
function M.use(L, saved)
  local u = { L = L, n = math.max(1, math.ceil(L / R.tlUse.bucketM)), b = {}, cars = {}, nCars = 0 }
  for _, r in ipairs(type(saved) == "table" and type(saved.b) == "table" and saved.b or {}) do
    local k, p = tonumber(r[1]), tonumber(r[2])
    if k and p and k >= 0 and k < u.n then
      u.b[k] = { p = p, tonumber(r[3]) or 0, tonumber(r[4]) or 0, tonumber(r[5]) or 0, tonumber(r[6]) or 0 }
    end
  end
  return u
end

function M.useSaved(u)
  local list = {}
  for k = 0, u.n - 1 do
    local b = u.b[k]
    if b then list[#list + 1] = { k, b.p, b[1], b[2], b[3], b[4] } end
  end
  return { v = 2, b = list }
end

local function ubucket(u, m) return math.floor((m % u.L) / R.tlUse.bucketM) % u.n end

-- Every frame for an AI car. m: metres past the line; wheels: beyond the kerbs; clean: running normally (no pits,
-- yellow, hazard or Safety Car). Counts its passes, and the ones that ran wide long enough to be a breach.
function M.sample(u, id, m, wheels, dt, clean)
  local c = u.cars[id]
  if not c then c = { done = {}, t = 0, w = 0, ks = {} }; u.cars[id] = c; u.nCars = u.nCars + 1 end
  if not clean then c.k, c.t, c.w, c.ks = nil, 0, 0, {}; return end
  local k = ubucket(u, m)
  if k ~= c.k then
    local step = c.k and (k - c.k) % u.n or 1
    if step <= 4 then                                         -- (a longer jump is a teleport)
      for j = step - 1, 0, -1 do
        local q = (k - j) % u.n
        local b = u.b[q] or { p = 0, 0, 0, 0, 0 }
        u.b[q] = b
        b.p, c.done[q] = b.p + 1, false
        if b.p > R.tlUse.memory then for i = 1, 4 do b[i] = b[i] / 2 end; b.p = b.p / 2 end   -- old passes fade
      end
    else c.t, c.w, c.ks = 0, 0, {} end
    c.k, u.spots = k, nil
  end
  if wheels >= 1 then
    c.t, c.w, c.ks[k] = c.t + dt, math.max(c.w, math.min(4, wheels)), true
  elseif c.t > 0 then
    if c.t >= R.trackLimitMinS then
      for q in pairs(c.ks) do
        if u.b[q] and not c.done[q] then u.b[q][c.w], c.done[q] = u.b[q][c.w] + 1, true end
      end
      u.spots = nil
    end
    c.t, c.w, c.ks = 0, 0, {}
  end
end

local function share(b)
  if not b or b.p < R.tlUse.minPasses then return 0, 0 end
  local out = b[1] + b[2] + b[3] + b[4]
  local sum, depth = 0, 4
  for w = 1, 4 do
    sum = sum + b[w]
    if sum >= R.tlUse.depthShare * out then depth = w; break end
  end
  return out / b.p, depth
end

-- the spots that are the circuit's line: { [bucket] = usual wheels wide }, the most used first up to the cap
local function spots(u)
  if u.spots then return u.spots end
  local list = {}
  for k, b in pairs(u.b) do
    local s, depth = share(b)
    if s >= R.tlUse.lineShare then list[#list + 1] = { k = k, s = s, depth = depth } end
  end
  table.sort(list, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.k < b.k end)
  u.spots = {}
  for i = 1, math.min(#list, math.floor(R.tlUse.maxLapShare * u.n)) do u.spots[list[i].k] = list[i].depth end
  return u.spots
end

local function around(u, m)
  local d = R.tlZones.marginM
  return { ubucket(u, m), ubucket(u, m - d), ubucket(u, m + d) }
end

-- This many wheels wide here: no more than the circuit's own line?
function M.isLine(u, m, wheels)
  local s = spots(u)
  for _, k in ipairs(around(u, m)) do if s[k] and wheels <= s[k] then return true end end
  return false
end

-- Do cars run wide here by themselves often enough that being off is no sign of being forced off?
function M.common(u, m)
  for _, k in ipairs(around(u, m)) do if share(u.b[k]) >= R.tlUse.commonShare then return true end end
  return false
end

-- Too few passes yet to tell this circuit's line from a mistake here? Never with no field to learn it from.
function M.unknown(u, m)
  if u.nCars < R.tlZones.carsToLearn then return false end
  local b = u.b[ubucket(u, m)]
  return not b or b.p < R.tlUse.minPasses
end

-- for the log: the share of the lap that counts as the circuit's line, in percent
function M.lineShare(u)
  local n = 0
  for _ in pairs(spots(u)) do n = n + 1 end
  return 100 * n / u.n
end

-- ── the older rule ("lenient") ─────────────────────────────────────────────────────────────────────────────────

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
