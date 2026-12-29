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

-- One design for every flag, at every circuit: the same pole, size, cloth and fold. Plain flags are drawn in their colour,
-- the patterned ones from their artwork (flags/*.png). Blue is plain here: the yellow stripe is the American flag.
local solid = { yellow = C.yellow, green = C.green, red = C.red, blue = rgbm(0.18, 0.5, 1, 1), white = C.white,
  black = rgbm(0.02, 0.02, 0.025, 1), purple = rgbm(0.55, 0.22, 0.86, 1) }
local art = { chequered = true, bw = true, oil = true, mechanical = true }
-- wave 1 = waved by the marshal; a small wave = a held flag stirring in the breeze (OURS).
function M.flag(kind, x, y, w, h, wave)
  local col, img = solid[kind], art[kind] and ("flags/" .. kind .. ".png")
  if not (col or img) then return end
  local amp = M.motion and wave or 0
  M.blade(x, y, w * 0.05, h, w * 0.08, C.white)                                   -- the pole
  local n, top, ch = 12, y + h * 0.05, h * 0.76
  local function edge(u, grow)
    local v = top + h * 0.055 * math.sin(u * 6.28 - M.now * 4.6 * amp)
    local px = x + w * (0.13 + 0.85 * u)
    return vec2(px + (u == 0 and -grow or u == 1 and grow or 0), v - grow + M.oy),
      vec2(px - w * 0.065 + (u == 0 and -grow or u == 1 and grow or 0), v + ch + grow + M.oy)
  end
  local function strips(grow, draw)
    local a, b = edge(0, grow)
    for i = 1, n do
      local c, d = edge(i / n, grow)
      draw(a, c, d, b, (i - 1) / n, i / n)
      a, b = c, d
    end
  end
  local function quad(a, c, d, b, colour)
    if ui.drawQuadFilled then ui.drawQuadFilled(a, c, d, b, fa(colour))
    else ui.drawTriangleFilled(a, c, d, fa(colour)); ui.drawTriangleFilled(a, d, b, fa(colour)) end
  end
  strips(w * 0.016, function(a, c, d, b) quad(a, c, d, b, C.mute) end)            -- an edge, so black shows on the panel
  local bleed = w * 0.006                                                 -- overlap: no seams between strips
  strips(0, function(a, c, d, b, u0, u1)
    if u1 < 1 then c, d = vec2(c.x + bleed, c.y), vec2(d.x + bleed, d.y) end
    if img and ui.drawImageQuad then
      ui.drawImageQuad(img, a, c, d, b, fa(rgbm(1, 1, 1, 1)), vec2(u0, 0), vec2(u1, 0), vec2(u1, 1), vec2(u0, 1))
    else quad(a, c, d, b, col or C.white) end
  end)
  strips(0, function(a, c, d, b, u0)                                               -- shade in the folds
    local slope = math.cos((u0 + 0.5 / n) * 6.28 - M.now * 4.6 * amp)
    if slope > 0 then quad(a, c, d, b, rgbm(0, 0, 0, 0.20 * slope)) end
  end)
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
-- A board held up at the line: a car's number (white on black) or "SC" (black on white, NCR App.8 2.4).
local function board(text, x, y, size, ink, back)
  M.rect(x, y, size, size, back)
  M.frame(x, y, size, size, C.mute, 2)
  M.fit(text, size * 0.62, x + size / 2, y + size * 0.13, size * 0.86, ink, M.F.num, 0.5)
end

-- What stands at the flag station, left to right: flags as { kind, wave }, boards as { board = text, sc = bool }.
function M.kit(f)
  local out, number = {}, false
  for _, k in ipairs(f.lamps or {}) do
    if k == "sc" then out[#out + 1] = { board = "SC", sc = true }
    elseif k == "number" then out[#out + 1], number = { board = f.number or "?" }, true
    else out[#out + 1] = { k, M.waved(k, f) and 1 or 0.25 } end
  end
  if f.number and not number then out[#out + 1] = { board = f.number } end
  return out
end

-- Same footprint for every directive so that a change of signal stays centred.
function M.flagStation(f, s)
  local w, h = 620 * s, 108 * s
  local key = f.lamps[1] or ""
  local accent = key == "purple" and rgbm(0.79, 0.53, 1, 1) or key ~= "black" and solid[key] or C.white
  local items = M.kit(f)
  local kit = #items > 0 and (#items * 84 + 26) * s or 0
  M.blade(0, 0, 596 * s, h, 24 * s, C.bg)
  if #items > 0 then M.blade(0, 0, kit, h, 24 * s, C.strip) end
  M.blade(0, 0, 5 * s, h, 24 * s, accent)
  M.blade(0, 104 * s, 596 * s, 4 * s, 1 * s, accent)
  M.marks(574 * s, 0, 104 * s, s, accent)
  for i, it in ipairs(items) do
    local cx = (26 + (i - 0.5) * 84) * s                       -- one size and one line for every flag and board
    if it.board then board(it.board, cx - 28 * s, 23 * s, 56 * s, it.sc and C.black or C.white, it.sc and C.white or C.black)
    else M.flag(it[1], cx - 38 * s, 20 * s, 76 * s, 64 * s, it[2]) end
  end
  local x = kit + 34 * s
  local right = 550 * s                                         -- clear of the three edge marks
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
