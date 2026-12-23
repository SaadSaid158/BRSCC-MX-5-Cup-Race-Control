-- carsound.lua: the engine sound of our own Safety Car (the Jaguar, a separate download). It has no FMOD bank, so race
-- control plays the loops in its folder (content/cars/<model>/rc_sound/engine_<rpm>.wav) at the car, crossfaded and
-- pitched to its engine speed. M.mix is pure; the rest is CSP-facing. No folder, no sound: nothing else changes.
local CX = require("compat")
local M = {}

M.MODEL = "brscc_jaguar_xf_sportbrake_sc"
M.BASES = { 900, 1650, 2150, 2650, 3000, 3700, 4300, 4900, 5500 }      -- the engine speeds of the loops
-- All OURS: a quiet road car (volumes 0..1, metres).
M.level = 0.8               -- outside, full throttle at high revs
M.insideOther = 0.3         -- heard from inside another car
M.insideOwn = 0.45          -- heard from its own seat
M.nearM, M.farM = 3, 140
M.smoothS = 0.06            -- engine speed and throttle eased over this, so a gear change isn't a click

-- volumes and pitches for each loop: only the two either side of rpm sound (equal power)
function M.mix(rpm, gas, bases)
  bases = bases or M.BASES
  local n, out = #bases, {}
  local loud = (0.30 + 0.45 * gas) * (0.55 + 0.75 * math.max(0, math.min(1, (rpm - 850) / 5200)))
  for k, b in ipairs(bases) do
    local w
    if rpm < b then w = k == 1 and 1 or math.max(0, (rpm - bases[k - 1]) / (b - bases[k - 1]))
    else w = k == n and 1 or math.max(0, (bases[k + 1] - rpm) / (bases[k + 1] - b)) end
    out[k] = { volume = math.sin(w * math.pi / 2) * loud, pitch = math.max(0.3, math.min(3, rpm / b)) }
  end
  return out
end

local cars = {}             -- car index -> { ev = { AudioEvent, ... }, rpm, gas } or false (not ours / no files)

local function load(i)
  if ac.getCarID(i) ~= M.MODEL then return false end
  local dir = ac.getFolder(ac.FolderID.ContentCars) .. "/" .. M.MODEL .. "/rc_sound/"
  local ev = {}
  for k, b in ipairs(M.BASES) do
    local file = ("%sengine_%04d.wav"):format(dir, b)
    if not io.fileExists(file) then for _, e in ipairs(ev) do e:dispose() end return false end
    local e = ac.AudioEvent.fromFile({ filename = file, use3D = true, loop = true }, true)
    e.volume, e.cameraExteriorMultiplier, e.cameraTrackMultiplier = 0, 1, 1
    e:setDistanceMin(M.nearM):setDistanceMax(M.farM)
    -- started once and left running; only its volume changes. A new event says isPlaying() before it has ever been
    -- started, so waiting for that left the car silent (seen in-game 2026-12-23)
    e:start()
    ev[k] = e
  end
  ac.log("BRSCC RC: Safety Car engine sound loaded (car " .. i .. ")")
  return { ev = ev, rpm = 900, gas = 0 }
end

local function silence(c)
  if c then for _, e in ipairs(c.ev) do e.volume = 0 end end
end

-- Every frame. on = the player's setting and the game isn't paused.
function M.update(sim, dt, on)
  if not (ac.AudioEvent and ac.AudioEvent.fromFile and ac.getCarID) then return end
  for i = 0, sim.carsCount - 1 do
    if cars[i] == nil then
      cars[i] = false
      CX.guard("carsoundLoad", function() cars[i] = load(i) end)
    end
    local c = cars[i]
    if c then CX.guard("carsound", function()
      local car = ac.getCar(i)
      if not on or not car then return silence(c) end
      local f = math.min(1, dt / M.smoothS)
      c.rpm = c.rpm + (math.max(700, car.rpm) - c.rpm) * f
      c.gas = c.gas + (car.gas - c.gas) * f
      local own = sim.focusedCar == i
      for k, m in ipairs(M.mix(c.rpm, c.gas)) do
        local e = c.ev[k]
        e.cameraInteriorMultiplier = own and M.insideOwn or M.insideOther
        e.volume, e.pitch = m.volume * M.level, m.pitch
        e:setPosition(car.position, car.look, car.up, car.velocity)
      end
    end) end
  end
end

return M
