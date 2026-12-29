-- Broadcast A2 drawing primitives. All dimensions are logical pixels before HUD scale.
local M = {}

M.C = {
  bg = rgbm(0.019, 0.026, 0.055, 0.96),
  strip = rgbm(0.082, 0.105, 0.16, 1),
  title = rgbm(0.92, 0.94, 1, 1),
  ink = rgbm(1, 1, 1, 1),
  mute = rgbm(0.76, 0.79, 0.85, 1),
  rule = rgbm(1, 1, 1, 0.12),
  row = rgbm(1, 1, 1, 0.05),
  accent = rgbm(1, 1, 1, 1),                  -- white: yellow only ever means a yellow flag
  timing = rgbm(1, 1, 1, 1),
  amber = rgbm(1, 0.62, 0.1, 1), red = rgbm(0.95, 0.22, 0.2, 1),
  yellow = rgbm(1, 0.84, 0, 1), green = rgbm(0.1, 0.7, 0.3, 1), black = rgbm(0, 0, 0, 1),
  white = rgbm(1, 1, 1, 1), seg = rgbm(0.30, 0.35, 0.41, 1), car = rgbm(0.85, 0.87, 0.9, 1),
  inset = rgbm(1, 1, 1, 0.05), plate = rgbm(0.13, 0.16, 0.22, 1),
  stripe = rgbm(0.8, 0.07, 0.17, 1), -- OURS: championship red
}
local C = M.C

-- By file, not by name: "Barlow Condensed:fonts/..." isn't found and CSP silently uses Segoe UI instead, which is half as
-- wide again (measured in-game 2026-12-29: "WHITMORE" at size 100 is 380 wide in this font, 557 in the stand-in).
local condensed = "fonts/BarlowCondensed-Bold.ttf"
M.F = { num = condensed, label = condensed, mono = "DM Mono:fonts/DMMono-Regular.ttf", body = "Segoe UI" }
M.ctx, M.oy = nil, 0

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

-- Fit complete numbers and instructions. Only driver names are allowed to elide.
function M.fit(text, size, x, y, width, col, font, align, name)
  text = tostring(text or "")
  if width <= 0 or text == "" then return end
  local tw = M.measure(text, size, font)
  if name and tw > width * 1.22 then
    local edges = { 0 }
    for after in text:gmatch("[%z\1-\127\194-\244][\128-\191]*()") do
      edges[#edges + 1] = after - 1
    end
    local lo, hi = 1, #edges
    while lo < hi do
      local mid = math.ceil((lo + hi) / 2)
      local candidate = text:sub(1, edges[mid]) .. "..."
      if M.measure(candidate, size * 0.84, font) <= width then lo = mid else hi = mid - 1 end
    end
    text = text:sub(1, edges[lo]) .. "..."
    tw = M.measure(text, size, font)
  end
  local actual = size * math.min(1, width / math.max(1, tw))
  M.text(text, actual, x, y + (size - actual) * 0.58, col, font, align)
end

function M.panel(w, h)
  M.oy = 0
  ui.drawRectFilled(vec2(0, 0), vec2(w, h), fa(C.bg), 4 * S())
end

function M.marks(x, y, h, s, colour)
  for j = 0, 2 do M.blade(x + j * 8 * s, y, 4 * s, h, h * 0.23, colour or C.stripe) end
end

function M.sample()
  -- The window runner labels arrange mode. A dot identifies synthetic content.
  local s = S()
  M.rect(0, 0, 6 * s, 6 * s, C.amber)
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
  if ui.drawQuadFilled then
    ui.drawQuadFilled(vec2(a[1], a[2] + M.oy), vec2(b[1], b[2] + M.oy),
      vec2(c[1], c[2] + M.oy), vec2(d[1], d[2] + M.oy), fa(col))
  else
    M.tri(a, b, c, col)
    M.tri(a, c, d, col)
  end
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
    if ui.drawQuadFilled then
      -- Overlap neighbouring strips by a fraction of a pixel to avoid anti-aliased seams.
      local bleed = i < 12 and w * 0.009 or 0
      ui.drawQuadFilled(vec2(a[1], a[2] + M.oy), vec2(c[1] + bleed, c[2] + M.oy),
        vec2(d[1] + bleed, d[2] + M.oy), vec2(b[1], b[2] + M.oy), fa(col))
    else
      M.tri(a, c, d, col)
      M.tri(a, d, b, col)
    end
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
function M.roll(key, text, size, x, y, col, font, align, width)
  local r = rolled[key]
  if not r or r.cur ~= text then rolled[key] = { cur = text, old = r and r.cur, at = M.now }; r = rolled[key] end
  local p = M.motion and M.prog(M.now - r.at, 0.3) or 1
  local function draw(value, top)
    if width then M.fit(value, size, x, top, width, col, font, align)
    else M.text(value, size, x, top, col, font, align) end
  end
  if p >= 1 or not r.old or not ui.pushClipRect then draw(text, y); return end
  local lh = size * 1.25
  local wMax = width or math.max(M.measure(text, size, font), (M.measure(r.old, size, font)))
  local x0 = x - wMax * (align or 0)
  ui.pushClipRect(vec2(x0 - 2, y + M.oy), vec2(x0 + wMax + 4, y + M.oy + lh), true)
  local a0 = M.alpha
  M.alpha = a0 * (1 - p); draw(r.old, y - p * lh * 0.8)
  M.alpha = a0 * p; draw(text, y + (1 - p) * lh * 0.8)
  M.alpha = a0
  ui.popClipRect()
end

-- A car-number board (shown with the black flag, a drive-through or black/white): black, white numerals.
local function numberBoard(num, x, y, size)
  M.rect(x, y, size, size, C.black)
  M.frame(x, y, size, size, C.white, 2)
  M.fit(num, size * 0.6, x + size / 2, y + size * 0.14, size * 0.94, C.white, M.F.num, 0.5)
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

-- Same footprint for every directive so that a change of signal stays centred.
function M.flagStation(f, s, t)
  local w, h = 620 * s, 108 * s
  local key = (f.lamps[1] or ""):gsub("^lp_", "")
  local accent = solid[key] or (key == "purple" and rgbm(0.79, 0.53, 1, 1)) or C.white
  local lamps, hasNumber, sc = {}, false, false
  for _, k in ipairs(f.lamps) do
    if k == "sc" then sc = true
    else
      lamps[#lamps + 1] = k
      if k == "number" then hasNumber = true end
    end
  end
  if f.number and not hasNumber then lamps[#lamps + 1] = "number" end
  local double = #lamps >= 2 and lamps[#lamps] == "yellow" and lamps[#lamps - 1] == "yellow"
  local cells = #lamps - (double and 1 or 0)
  local cell = cells == 1 and 110 or 78
  local kit = cells > 0 and (cells * cell + 24) * s or 0
  M.blade(0, 0, 596 * s, h, 24 * s, C.bg)
  if cells > 0 then M.blade(0, 0, kit, h, 24 * s, C.strip) end
  M.blade(0, 0, 5 * s, h, 24 * s, accent)
  M.blade(0, 104 * s, 596 * s, 4 * s, 1 * s, accent)
  M.marks(574 * s, 0, 104 * s, s, accent)
  for i = 1, cells do
    local k = lamps[i]
    local cx = (24 + (i - 0.5) * cell) * s
    if double and i == cells then
      local a = math.min(cell - 12, 82) * s
      M.flag("yellow", cx - a * 0.38, 44 * s, a, 55 * s, 1)
      M.flag("yellow", cx - a * 0.60, 7 * s, a, 55 * s, 1)
    elseif k == "number" then numberBoard(f.number or "?", cx - 32 * s, 20 * s, 64 * s)
    elseif k:sub(1, 3) == "lp_" then
      local kind = k:sub(4)
      M.lightPanel(kind, cx - 32 * s, 20 * s, 64 * s, 64 * s, M.waved(kind, f) or (kind == "sc" and not f.inLap), t)
    else
      local a = math.min(cell - 10, 96) * s
      -- a black flag on a black panel needs an edge to be seen
      if k == "black" or k == "bw" or k == "mechanical" then
        M.rect(cx - a / 2 - 2 * s, 50 * s - a * 0.36, a + 4 * s, a * 0.72 + 4 * s, C.mute)
      end
      M.flag(k, cx - a / 2, 52 * s - a * 0.36, a, a * 0.72, M.waved(k, f) and 1 or 0.25)
    end
  end
  if sc then
    M.rect(498 * s, 30 * s, 64 * s, 50 * s, C.white)
    M.text("SC", 39 * s, 530 * s, 30 * s, C.black, M.F.num, 0.5)
    if not f.inLap then
      local lamp = M.pulse(0.52) > 0.36 and C.amber or C.seg
      for i = 0, 1 do M.rect((500 + i * 32) * s, 21 * s, 28 * s, 6 * s, lamp) end
    end
  end
  local x = kit + 34 * s
  local right = (sc and 485 or 550) * s      -- clear of the three edge marks
  local post = f.post and ("POST " .. f.post)
  local pw = post and (M.measure(post, 18 * s, M.F.label) + 14 * s) or 0
  M.fit(f.title, 33 * s, x, (f.line2 and 5 or 14) * s, right - x - pw, accent, M.F.num)
  if post then M.text(post, 18 * s, right, 16 * s, C.mute, M.F.label, 1) end
  if f.line1 then M.fit(f.line1:upper(), 21 * s, x, (f.line2 and 44 or 56) * s, right - x, C.ink, M.F.label) end
  if f.line2 then M.fit(f.line2, 15 * s, x, 74 * s, right - x, C.mute, M.F.body) end
  return w, h
end

function M.pitBoard(lines, s)
  local w, h = 154 * s, (36 + #lines * 48) * s
  M.panel(w, h)
  M.blade(0, 0, w - 9 * s, 30 * s, 7 * s, C.stripe)
  M.text("PIT BOARD", 19 * s, w / 2, 3 * s, C.white, M.F.label, 0.5)
  local age = M.since("pitBoard", table.concat(lines, "|"))
  local a = M.alpha
  for i, line in ipairs(lines) do
    local y = (32 + (i - 1) * 48) * s
    M.alpha = a * (0.65 + 0.35 * M.prog(age - (i - 1) * 0.05, 0.18))
    if i > 1 then M.hline(12 * s, y, w - 24 * s) end
    M.fit(line, 36 * s, w / 2, y, w - 16 * s, C.white, i == 1 and M.F.num or M.F.mono, 0.5)
  end
  M.alpha = a
  return w, h
end

function M.resetMotion() timers, rolled = {}, {} end
return M
