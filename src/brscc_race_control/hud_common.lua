-- hud_common.lua: the HUD's drawing kit, in the plain Assetto Corsa app style, so the panels sit
-- coherently with AC's own apps (Track Description, G Meter, Tyres...): a dark blue-grey translucent
-- panel, square corners, a slim title strip with a small grey centred title, Segoe UI type.
-- Flags are real flag images (flags/*.png, credits in flags/CREDITS.txt), never drawn in code.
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
}
local C = M.C

M.F = { num = "Segoe UI;Weight=SemiBold", label = "Segoe UI", body = "Segoe UI" }

M.ctx, M.oy = nil, 0
local TITLE_H = 22

local function S() return M.ctx and M.ctx.scale or 1 end

function M.rect(x, y, w, h, col) ui.drawRectFilled(vec2(x, y + M.oy), vec2(x + w, y + h + M.oy), col, 0) end
function M.frame(x, y, w, h, col, t) ui.drawRect(vec2(x, y + M.oy), vec2(x + w, y + h + M.oy), col, 0, nil, t or 1) end
function M.hline(x, y, w, col) M.rect(x, y, w, 1, col or C.rule) end
function M.tri(a, b, c, col) ui.drawTriangleFilled(vec2(a[1], a[2] + M.oy), vec2(b[1], b[2] + M.oy), vec2(c[1], c[2] + M.oy), col) end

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
  ui.dwriteDrawText(text, size, vec2(x, y + M.oy), col or C.ink)
  ui.popDWriteFont()
end

-- An AC-style panel: the title strip, then the body; content drawn after this sits below the strip.
-- Returns nothing; the window runner adds the strip's height (M.oy) to the window size.
function M.panel(w, h, title)
  local s = S()
  local th = TITLE_H * s
  M.oy = 0
  ui.drawRectFilled(vec2(0, 0), vec2(w, th), C.strip, 0)
  ui.drawRectFilled(vec2(0, th), vec2(w, th + h), C.bg, 0)
  if title then
    ui.pushDWriteFont(M.F.label)
    local tw = ui.measureDWriteText(title, 13 * s).x
    ui.dwriteDrawText(title, 13 * s, vec2((w - tw) / 2, 3 * s), C.title)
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

function M.flag(kind, x, y, w, h)
  local f = FLAG[kind]
  if not f then return end
  ui.drawImage("flags/" .. f .. ".png", vec2(x, y + M.oy), vec2(x + w, y + h + M.oy))
  M.frame(x, y, w, h, rgbm(0, 0, 0, 0.5))
end

-- A car-number board (shown with the black flag, a drive-through or black/white): black, white numerals.
local function numberBoard(num, x, y, size)
  M.rect(x, y, size, size, C.black)
  M.frame(x, y, size, size, C.white, 2)
  M.text(tostring(num), size * 0.6, x + size / 2, y + size * 0.14, C.white, M.F.num, 0.5)
  return size
end

-- The flag panel. f = { lamps = {kinds}, title, line1, line2, number, post } -> w, h
function M.flagStation(f, s, t)
  local fw, fh, gap, pad = 84 * s, 63 * s, 8 * s, 10 * s
  local kitW = 0
  for _, k in ipairs(f.lamps) do kitW = kitW + (k == "number" and fh or fw) + gap end
  if f.number and f.lamps[1] == "black" then kitW = kitW + fh * 0.7 + gap end
  local tw = math.max(M.measure(f.title, 24 * s, M.F.num), f.line1 and M.measure(f.line1, 15 * s) or 0,
    f.line2 and M.measure(f.line2, 13 * s) or 0)
  local w, h = pad + kitW + tw + pad, fh + 2 * pad
  M.panel(w, h, f.post and ("POST " .. f.post) or "RACE CONTROL")
  local x = pad
  for _, k in ipairs(f.lamps) do
    if k == "number" then x = x + numberBoard(f.number or "?", x, pad, fh) + gap
    else
      M.flag(k, x, pad, fw, fh)
      if k == "sc" then M.text("SC", fh * 0.5, x + fw / 2, pad + fh * 0.2, C.black, M.F.num, 0.5) end
      x = x + fw + gap
    end
  end
  if f.number and f.lamps[1] == "black" then x = x + numberBoard(f.number, x, pad + fh * 0.15, fh * 0.7) + gap end
  M.text(f.title, 24 * s, x, pad - 4 * s, C.ink, M.F.num)
  if f.line1 then M.text(f.line1, 15 * s, x, pad + 26 * s, C.ink) end
  if f.line2 then M.text(f.line2, 13 * s, x, pad + 46 * s, C.mute) end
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
  for _, l in ipairs(lines) do M.text(l, 40 * s, w / 2, y - 6 * s, C.ink, M.F.num, 0.5); y = y + 46 * s end
  return w, h
end

return M
