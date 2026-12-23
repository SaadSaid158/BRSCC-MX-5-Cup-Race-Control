-- pitexit.lua: where the Safety Car waits: the end of the pit lane, just before it joins the track. Pure logic.
-- Read from the track's own AI paths (ai/pit_lane.ai and ai/fast_lane.ai), which every AC circuit has.
local M = {}

-- a little-endian 32-bit float / integer at byte i (1-based) of s
local function int(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return a + b * 256 + c * 65536 + d * 16777216
end
local function float(s, i)
  local n = int(s, i)
  local sign = n >= 2147483648 and -1 or 1
  local e = math.floor(n / 8388608) % 256
  local m = n % 8388608
  if e == 0 then return sign * m * 2 ^ -149 end
  return sign * (1 + m / 8388608) * 2 ^ (e - 127)
end

-- An AC AI path: a 16-byte header (version, number of points, ...), then 20 bytes a point: x, y, z, metres, id.
-- -> { {x=, y=, z=}, ... } or nil
function M.parse(s)
  if type(s) ~= "string" or #s < 36 then return nil end
  local n = int(s, 5)
  if n < 2 or #s < 16 + 20 * n then return nil end
  local out = {}
  for k = 0, n - 1 do
    local i = 17 + 20 * k
    out[k + 1] = { x = float(s, i), y = float(s, i + 4), z = float(s, i + 8) }
  end
  return out
end

-- The last point of the pit path still minM metres from the racing line, and the direction of travel there. offTrack(p),
-- if given, has to agree that the point is off the circuit: the racing line can be a whole track width away from it.
-- -> pos, dir (or nil: the pit lane never leaves the racing line)
function M.find(line, pit, minM, offTrack)
  if not (line and pit) then return nil end
  local min2 = minM * minM
  for k = #pit - 1, 1, -1 do
    local p, best = pit[k], math.huge
    for _, q in ipairs(line) do
      local d = (q.x - p.x) ^ 2 + (q.z - p.z) ^ 2
      if d < best then best = d end
    end
    if best >= min2 and (not offTrack or offTrack(p)) then
      local q = pit[math.min(#pit, k + 3)]
      local dx, dz = q.x - p.x, q.z - p.z
      local n = math.sqrt(dx * dx + dz * dz)
      if n < 0.01 then return nil end
      return p, { x = dx / n, y = 0, z = dz / n }
    end
  end
  return nil
end

-- Where the pit lane leaves the racing line, as a fraction of the lap: the first point minM metres away. nil if none.
function M.entry(line, pit, minM)
  if not (line and pit) then return nil end
  local min2 = minM * minM
  for k = 1, #pit do
    local p, best, at = pit[k], math.huge, 1
    for j, q in ipairs(line) do
      local d = (q.x - p.x) ^ 2 + (q.z - p.z) ^ 2
      if d < best then best, at = d, j end
    end
    if best >= min2 then return (at - 1) / #line end
  end
  return nil
end

return M
