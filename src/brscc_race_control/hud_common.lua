-- hud_common.lua: the HUD's drawing kit, in the plain Assetto Corsa app style, so the panels sit
-- coherently with AC's own apps (Track Description, G Meter, Tyres...): a dark blue-grey translucent
-- panel, square corners, a slim title strip with a small grey centred title, Segoe UI type.
-- Broadcast solid flags use geometry. Patterned flags retain the credited artwork in flags/.
-- Every panel draws from its own window's origin; the title strip is added here, and M.oy shifts the
-- panel's own content down below it.
local M = {}

M.C = {
  bg = rgbm(0.11, 0.14, 0.22, 0.78),          -- AC app panel
  strip = rgbm(0.09, 0.11, 0.17, 0.9),        -- title strip
  title = rgbm(0.82, 0.84, 0.88, 1),
  ink = rgbm(1, 1, 1, 1),
  mute = rgbm(0.68, 0.71, 0.77, 1),
  rule = rgbm(1, 1, 1, 0.12),
  row = rgbm(1, 1, 1, 0.05),
  accent = rgbm(1, 1, 1, 1),                  -- white: yellow only ever means a yellow flag
  timing = rgbm(1, 1, 1, 1),
  amber = rgbm(1, 0.62, 0.1, 1), red = rgbm(0.95, 0.22, 0.2, 1),
  yellow = rgbm(1, 0.84, 0, 1), green = rgbm(0.1, 0.7, 0.3, 1), black = rgbm(0, 0, 0, 1),
  white = rgbm(1, 1, 1, 1), seg = rgbm(1, 1, 1, 0.18), car = rgbm(0.85, 0.87, 0.9, 1),
  inset = rgbm(1, 1, 1, 0.05), plate = rgbm(1, 1, 1, 0.05),
  stripe = rgbm(0.8, 0.07, 0.17, 1),          -- OURS: a thin championship-red rule under each title strip
}
local C = M.C

M.F = { num = "Segoe UI;Weight=SemiBold", label = "Segoe UI", body = "Segoe UI" }

M.ctx, M.oy = nil, 0
local TITLE_H = 22

local function S() return M.ctx and M.ctx.scale or 1 end

-- ── motion kit ──────────────────────────────────────────────────────────────────────────────
-- Display only: nothing here feeds race control. M.now is the UI clock (set per frame by the window runner),
-- M.motion = false (Settings > Display > Reduce motion) puts every animation at its end state at once.
M.now, M.motion, M.alpha = 0, true, 1
local timers = {}
-- seconds since `value` last changed for `key` (a fresh key counts as a change)
function M.since(key, value)
  local t = timers[key]
  if not t or t.v ~= value then t = { v = value, at = M.now }; timers[key] = t end
  return M.motion and (M.now - t.at) or 1e9
end
function M.forget(key) timers[key] = nil end
M.ease = {
  out = function(x) x = 1 - x; return 1 - x * x * x end,                        -- cubic ease-out
  back = function(x) local c = 1.7; x = x - 1; return 1 + (c + 1) * x * x * x + c * x * x end,   -- slight overshoot
  inout = function(x) return 0.5 - 0.5 * math.cos(math.pi * x) end,
}
-- 0..1 over `dur` seconds from age, eased
function M.prog(age, dur, ease)
  local x = math.max(0, math.min(1, age / dur))
  return (ease or M.ease.out)(x)
end
-- a slow 0..1 breathing value (period in seconds)
function M.pulse(period) return M.motion and (0.5 - 0.5 * math.cos(2 * math.pi * M.now / period)) or 1 end
-- the colour with the panel's fade applied
local function fa(c)
  if M.alpha >= 0.999 or not c then return c end
  return rgbm(c.r, c.g, c.b, (c.mult or 1) * M.alpha)
end
M.fa = fa

function M.rect(x, y, w, h, col) ui.drawRectFilled(vec2(x, y + M.oy), vec2(x + w, y + h + M.oy), fa(col), 0) end
function M.frame(x, y, w, h, col, t) ui.drawRect(vec2(x, y + M.oy), vec2(x + w, y + h + M.oy), fa(col), 0, nil, t or 1) end
function M.hline(x, y, w, col) M.rect(x, y, w, 1, col or C.rule) end
function M.tri(a, b, c, col) ui.drawTriangleFilled(vec2(a[1], a[2] + M.oy), vec2(b[1], b[2] + M.oy), vec2(c[1], c[2] + M.oy), fa(col)) end
function M.circle(x, y, r, col) ui.drawCircleFilled(vec2(x, y + M.oy), r, fa(col), 24) end

function M.measure(text, size, font)
  ui.pushDWriteFont(font or M.F.body)
  local v = ui.measureDWriteText(text, size)
  ui.popDWriteFont()
  return v.x, v.y
end

-- align: 0 = left, 0.5 = centre, 1 = right (x is the anchor)
function M.text(text, size, x, y, col, font, align)
  ui.pushDWriteFont(font or M.F.body)
  if align and align > 0 then x = x - ui.measureDWriteText(text, size).x * align end
  ui.dwriteDrawText(text, size, vec2(x, y + M.oy), fa(col or C.ink))
  ui.popDWriteFont()
end

-- An AC-style panel: the title strip, then the body; content drawn after this sits below the strip.
-- Returns nothing; the window runner adds the strip's height (M.oy) to the window size.
function M.panel(w, h, title)
  local s = S()
  local th = TITLE_H * s
  M.oy = 0
  ui.drawRectFilled(vec2(0, 0), vec2(w, th), fa(C.strip), 0)
  ui.drawRectFilled(vec2(0, th), vec2(w, th + h), fa(C.bg), 0)
  -- the red rule draws itself in from the centre as the panel appears
  local grow = M.prog(M.since("rule:" .. (title or ""), true), 0.45)
  ui.drawRectFilled(vec2(w / 2 * (1 - grow), th - 2 * s), vec2(w / 2 * (1 + grow), th), fa(C.stripe), 0)
  if title then
    ui.pushDWriteFont(M.F.label)
    local tw = ui.measureDWriteText(title, 13 * s).x
    ui.dwriteDrawText(title, 13 * s, vec2((w - tw) / 2, 3 * s), fa(C.title))
    ui.popDWriteFont()
  end
  M.oy = th
end

-- small radius helpers kept for the panels' calls (AC panels are square)
function M.inner() return 0 end
function M.radius() return 0 end

function M.sample(w, col)
  M.text("SAMPLE", 11 * S(), w - 8 * S(), 3 * S(), col or C.mute, M.F.label, 1)
end

-- Flag images by kind (flags/*.png).
local FLAG = { yellow = "yellow", green = "green", red = "red", blue = "blue", black = "black", white = "white",
  chequered = "chequered", bw = "bw", oil = "oil", mechanical = "mechanical", purple = "purple", sc = "yellow" }

-- Which signals a marshal waves (NCR Ch.12 App.8 1.7): yellow, double yellow and green are waved; blue and the
-- oil flag are waved or stationary (the signal says which); red is held steady, not waved (Ch.13 App.2 4.18). Black,
-- black/white and the mechanical flag are shown with the car's number, held still. The chequered flag is
-- waved by convention (OURS: the NCR doesn't say).
local WAVED = { yellow = true, green = true, chequered = true }
function M.waved(kind, f)
  if WAVED[kind] then return true end
  if kind == "blue" or kind == "oil" then return f and f.title and f.title:find("WAVED") ~= nil or false end
  return false
end

-- A flag image; wave > 0 ripples it like cloth from the hoist (left edge), with soft shading in the folds.
-- wave 1 = waved by the marshal (fast, deep folds); a small wave = a held flag stirring in the breeze (OURS).
-- Slanted strip, given a lower-left origin in X and a top edge in Y.
function M.blade(x, y, w, h, lean, col)
  if w <= 0 or h <= 0 then return end
  local a, b = { x + lean, y }, { x + lean + w, y }
  local c, d = { x + w, y + h }, { x, y + h }
  M.tri(a, b, c, col)
  M.tri(a, c, d, col)
end

local solid = { yellow = C.yellow, green = C.green, red = C.red, blue = rgbm(0.18, 0.5, 1, 1) }
local function ribbon(kind, x, y, w, h, wave)
  local col = solid[kind]
  local amp = M.motion and wave or 0
  M.blade(x, y + h * 0.08, w * 0.06, h * 0.89, w * 0.15, C.white)
  local function edge(u)
    local v = y + h * (0.14 + 0.058 * math.sin(u * 6.28 - M.now * 4.6 * amp))
    local px = x + w * (0.225 + 0.77 * u)
    return { px, v }, { px - w * 0.098, v + h * 0.59 }
  end
  local a, b = edge(0)
  for i = 1, 12 do
    local c, d = edge(i / 12)
    M.tri(a, c, d, col)
    M.tri(a, d, b, col)
    a, b = c, d
  end
end

function M.flag(kind, x, y, w, h, wave)
  if solid[kind] then return ribbon(kind, x, y, w, h, wave or 0) end
  local f = FLAG[kind]
  if not f then return end
  local img = "flags/" .. f .. ".png"
  if wave and wave > 0 and M.motion and ui.drawImageQuad and ui.drawQuadFilled then
    local n, amp, t = 12, h * 0.07 * wave, M.now
    local fq = 3 + 6 * math.min(1, wave)            -- a breeze is slower than a marshal's arm
    local function dy(u) return amp * u * math.sin(t * fq - u * 5.5) end
    local function dx(u) return -w * 0.03 * wave * u * (0.5 + 0.5 * math.sin(t * fq - u * 5.5 + 1.2)) end
    local tint = fa(rgbm(1, 1, 1, 1))
    for i = 0, n - 1 do
      local u0, u1 = i / n, (i + 1) / n
      local x0, x1 = x + u0 * w + dx(u0), x + u1 * w + dx(u1)
      local a0, a1 = y + dy(u0) + M.oy, y + dy(u1) + M.oy
      local p1, p2, p3, p4 = vec2(x0, a0), vec2(x1, a1), vec2(x1, a1 + h), vec2(x0, a0 + h)
      ui.drawImageQuad(img, p1, p2, p3, p4, tint, vec2(u0, 0), vec2(u1, 0), vec2(u1, 1), vec2(u0, 1))
      local slope = (dy(u1) - dy(u0)) / math.max(1, amp)
      if slope > 0 then ui.drawQuadFilled(p1, p2, p3, p4, fa(rgbm(0, 0, 0, math.min(0.28, slope * 0.9)))) end
    end
    return
  end
  ui.drawImage(img, vec2(x, y + M.oy), vec2(x + w, y + h + M.oy), fa(rgbm(1, 1, 1, 1)))
  M.frame(x, y, w, h, rgbm(0, 0, 0, 0.5))
end

-- A value that rolls over when it changes, like a timing tower: the old text slides up and out, the new one comes
-- up from below (0.3 s), clipped to its line. Same arguments as M.text plus a timer key.
local rolled = {}
function M.roll(key, text, size, x, y, col, font, align)
  local r = rolled[key]
  if not r or r.cur ~= text then rolled[key] = { cur = text, old = r and r.cur, at = M.now }; r = rolled[key] end
  local p = M.motion and M.prog(M.now - r.at, 0.3) or 1
  if p >= 1 or not r.old or not ui.pushClipRect then M.text(text, size, x, y, col, font, align); return end
  local lh = size * 1.25
  local wMax = math.max(M.measure(text, size, font), M.measure(r.old, size, font))
  local x0 = x - wMax * (align or 0)
  ui.pushClipRect(vec2(x0 - 2, y + M.oy), vec2(x0 + wMax + 4, y + M.oy + lh), true)
  local a0 = M.alpha
  M.alpha = a0 * (1 - p); M.text(r.old, size, x, y - p * lh * 0.8, col, font, align)
  M.alpha = a0 * p; M.text(text, size, x, y + (1 - p) * lh * 0.8, col, font, align)
  M.alpha = a0
  ui.popClipRect()
end

-- A race-number plate as on the cars: white, black numerals -> width
function M.plate(num, x, y, h)
  local txt = tostring(num or "?")
  local w = math.max(h * 1.25, M.measure(txt, h * 0.8, M.F.num) + h * 0.4)
  M.rect(x, y, w, h, C.white)
  M.text(txt, h * 0.72, x + w / 2, y + h * 0.04, C.black, M.F.num, 0.5)
  return w
end

-- A car-number board (shown with the black flag, a drive-through or black/white): black, white numerals.
local function numberBoard(num, x, y, size)
  M.rect(x, y, size, size, C.black)
  M.frame(x, y, size, size, C.white, 2)
  M.text(tostring(num), size * 0.6, x + size / 2, y + size * 0.14, C.white, M.F.num, 0.5)
  return size
end

-- A marshal light panel (NCR App.8 1.1, 1.7): a black LED face lit in the signal's colour, flashing for a waved
-- signal (on/off at 2 Hz; steady with reduce motion). sc: "SC" in amber LEDs; oil: yellow and red stripes.
local LED = { yellow = rgbm(1, 0.78, 0.05, 1), green = rgbm(0.15, 0.95, 0.35, 1), red = rgbm(1, 0.12, 0.1, 1),
  purple = rgbm(0.68, 0.3, 1, 1), blue = rgbm(0.25, 0.55, 1, 1), white = rgbm(0.95, 0.95, 0.95, 1),
  sc = rgbm(1, 0.7, 0.05, 1) }
function M.lightPanel(kind, x, y, size, h, flashing, t)
  M.rect(x, y, size, h, rgbm(0.04, 0.04, 0.05, 1))
  M.frame(x, y, size, h, rgbm(0.35, 0.37, 0.42, 1))
  local lit = not (flashing and M.motion) or (M.now * 2) % 1 < 0.6
  local n, inset = 7, size * 0.1
  local cell = (size - 2 * inset) / n
  local dot = cell * 0.62
  for r = 0, n - 1 do
    for c = 0, n - 1 do
      local dy = inset + r * cell
      if dy + dot <= h then
        local col
        if kind == "sc" then col = nil
        elseif kind == "oil" then col = (c % 2 == 0) and LED.yellow or LED.red
        else col = LED[kind] or LED.white end
        local on = lit and col
        M.rect(x + inset + c * cell, y + dy, dot, dot, on and col or rgbm(0.14, 0.14, 0.16, 1))
      end
    end
  end
  if kind == "sc" and lit and h > size * 0.6 then M.text("SC", size * 0.5, x + size / 2, y + size * 0.2, LED.sc, M.F.num, 0.5) end
end

-- The flag panel. f = { lamps = {kinds}, title, line1, line2, number, post } -> w, h
function M.flagStation(f, s, t, age)
  age = age or 1e9
  local fw, fh, gap, pad = 84 * s, 63 * s, 8 * s, 10 * s
  local kitW = 0
  for _, k in ipairs(f.lamps) do kitW = kitW + ((k == "number" or k:sub(1, 3) == "lp_") and fh or fw) + gap end
  if f.number and f.lamps[1] == "black" then kitW = kitW + fh * 0.7 + gap end
  local tw = math.max(M.measure(f.title, 24 * s, M.F.num), f.line1 and M.measure(f.line1, 15 * s) or 0,
    f.line2 and M.measure(f.line2, 13 * s) or 0)
  if f.post then tw = math.max(tw, M.measure(f.title, 24 * s, M.F.num) + M.measure("POST " .. f.post, 14 * s, M.F.label) + 18 * s) end
  tw = math.max(tw, 330 * s)   -- a steady width: the panel doesn't jump sideways as signals change
  local w, h = pad + kitW + tw + 7 * pad, fh + 2 * pad
  -- Signals appear straight away. Only announcements get the full opening animation.
  local key = (f.lamps[1] or ""):gsub("^lp_", "")
  local accent = solid[key] or (key == "sc" and C.yellow) or C.white
  local lean = 18 * s
  M.blade(0, 0, w - lean, h, lean, rgbm(0.045, 0.064, 0.105, 0.97))
  M.blade(0, 0, 5 * s, h, lean, accent)
  M.blade(0, h - 3 * s, w - lean, 3 * s, 0, accent)
  for j = 1, 3 do M.blade(w - lean - j * 7 * s, 0, 4 * s, h, lean, accent) end
  local x = 3 * pad
  for i, k in ipairs(f.lamps) do
    -- each board unfolds from its top edge with a little overshoot, the next one 70 ms behind
    local e = math.min(1.05, M.prog(age - (i - 1) * 0.07, 0.34, M.ease.back))
    local bh = fh * e
    if k == "number" then x = x + numberBoard(f.number or "?", x, pad, fh) + gap
    elseif k:sub(1, 3) == "lp_" then
      if bh > 1 then M.lightPanel(k:sub(4), x, pad, fh, bh, M.waved(k:sub(4), f) or k == "lp_sc", t) end
      x = x + fh + gap
    else
      if k == "sc" then                           -- the SC board: black SC on white (NCR App.8 2.4; Ch.10 App.2 3.5f)
        if bh > 1 then M.rect(x, pad, fw, bh, C.white); M.frame(x, pad, fw, bh, rgbm(0, 0, 0, 0.5)) end
        if e > 0.6 then M.text("SC", fh * 0.55, x + fw / 2, pad + fh * 0.16, C.black, M.F.num, 0.5) end
      -- waved signals get the full wave; held ones (red, black, BW, mechanical, stationary blue / oil) just stir
      elseif bh > 1 then M.flag(k, x, pad, fw, bh, (M.waved(k, f) and 1 or 0.25) * math.min(1, e)) end
      x = x + fw + gap
    end
  end
  if f.number and f.lamps[1] == "black" then x = x + numberBoard(f.number, x, pad + fh * 0.15, fh * 0.7) + gap end
  -- the words follow the boards: each line slides in from the right and fades up, 60 ms apart
  local a0 = M.alpha
  local function line(k, text, size, y, col, font)
    local p = M.prog(age - 0.12 - k * 0.06, 0.3)
    M.alpha = a0 * p
    M.text(text, size, x + (1 - p) * 14 * s, y, col, font)
  end
  line(0, f.title, 24 * s, pad - 4 * s, accent, M.F.num)
  if f.post then M.text("POST " .. f.post, 14 * s, x + tw, pad + 3 * s, C.mute, M.F.label, 1) end
  if f.line1 then line(1, f.line1, 15 * s, pad + 26 * s, C.ink) end
  if f.line2 then line(2, f.line2, 13 * s, pad + 46 * s, C.mute) end
  M.alpha = a0

  return w, h
end

-- The pit board, as an AC-style panel with board lettering.
function M.pitBoard(lines, s)
  local pad = 12 * s
  local wmax = 0
  for _, l in ipairs(lines) do wmax = math.max(wmax, M.measure(l, 40 * s, M.F.num)) end
  local w, h = math.max(120 * s, wmax + 2 * pad), #lines * 46 * s + 2 * pad - 6 * s
  M.panel(w, h, "PIT BOARD")
  local y = pad
  -- a new board: the crew slots each line in, top to bottom, 90 ms apart
  local age = M.since("pitBoard", table.concat(lines, "|"))
  local a0 = M.alpha
  for k, l in ipairs(lines) do
    local p = M.prog(age - (k - 1) * 0.09, 0.28, M.ease.back)
    M.alpha = a0 * math.min(1, p)
    M.text(l, 40 * s, w / 2 + (1 - p) * 20 * s, y - 6 * s, C.ink, M.F.num, 0.5)
    y = y + 46 * s
  end
  M.alpha = a0
  return w, h
end

return M
