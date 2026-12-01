-- testscn.lua: test scenarios for the in-game test (Settings > Testing). Not race rules: a way to make
-- the incidents a clean race never has, so flags, the Safety Car, the red flag, blue flags and contact
-- judgements can be checked on demand. Race control then judges the result like any other incident.
-- Picking is pure; the main script does the physics.
local M = {}

M.slowKmh = 70        -- a crawling car: the leaders lap it within a few laps (blue flags)
M.rearBehindM = 4.3   -- rear contact: drop the attacker this far behind the target (centres; an MX-5 is 3.9 m)
M.rearClosingMs = 8   -- ...closing this fast
M.sideM = 2.0         -- side contact: put the attacker alongside, this far across
M.sideClosingMs = 3   -- ...moving across onto the target this fast
M.edgeLat = 0.85     -- a car stopped by a scenario is moved this far across (-1..1): the edge, still on the track
M.recoverAfterS = 40  -- my stopped car: "recovered" this long after the Safety Car comes out

function M.new() return { stopped = {}, slow = {}, pit = {}, log = {} } end

-- cars: { {i=, ai=bool, sc=bool, inPit=bool, speedKmh=, pos=n (race position)}, ... }
-- The n AI cars running nearest mid-field, never the Safety Car, the player, a car in the pits or one
-- already stopped by a scenario. -> { i, ... } (fewer if not enough cars)
function M.pick(st, cars, n, minKmh)
  local pool = {}
  for _, c in ipairs(cars) do
    if c.ai and not c.sc and not c.inPit and not st.stopped[c.i] and (c.speedKmh or 0) >= (minKmh or 0) then
      pool[#pool + 1] = c
    end
  end
  table.sort(pool, function(a, b) return a.pos < b.pos end)
  local mid = math.floor(#pool / 2) + 1
  local out = {}
  for k = 0, #pool - 1 do                       -- mid, mid+1, mid-1, mid+2, ...
    local off = (k % 2 == 0) and (k / 2) or -((k + 1) / 2)
    local c = pool[mid + off]
    if c then out[#out + 1] = c.i end
    if #out >= n then break end
  end
  return out
end

-- A pair for a contact: an attacker and the car just ahead of it on the road, both AI and running.
-- -> attacker, target (or nil)
function M.pickPair(st, cars, minKmh)
  local one = M.pick(st, cars, 1, minKmh)[1]
  if not one then return nil end
  local byPos = {}
  for _, c in ipairs(cars) do byPos[c.pos] = c end
  local me
  for _, c in ipairs(cars) do if c.i == one then me = c end end
  local ahead = byPos[me.pos - 1]
  if ahead and ahead.ai and not ahead.sc and not ahead.inPit and not st.stopped[ahead.i] then return one, ahead.i end
  local behind = byPos[me.pos + 1]
  if behind and behind.ai and not behind.sc and not behind.inPit and not st.stopped[behind.i] then return behind.i, one end
  return nil
end

-- The speed cap for a car under a scenario (min with whatever race control already wants).
function M.cap(st, i, paceKmh)
  if st.slow[i] then return paceKmh and math.min(paceKmh, M.slowKmh) or M.slowKmh end
  return paceKmh
end

-- Placement for a contact. tgt: { pos, vel, look, side } (vector tables); kind "rear" | "side".
-- -> pos, dir, vel for the attacker
function M.place(kind, tgt)
  local p, l, s, v = tgt.pos, tgt.look, tgt.side, tgt.vel
  if kind == "rear" then
    local d = M.rearBehindM
    return { x = p.x - l.x * d, y = p.y, z = p.z - l.z * d }, l,
      { x = v.x + l.x * M.rearClosingMs, y = v.y, z = v.z + l.z * M.rearClosingMs }
  end
  local d = M.sideM
  return { x = p.x + s.x * d, y = p.y, z = p.z + s.z * d }, l,
    { x = v.x - s.x * M.sideClosingMs, y = v.y, z = v.z - s.z * M.sideClosingMs }
end

return M
