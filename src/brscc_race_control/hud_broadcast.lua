-- Broadcast A2 window chrome. Native inputs keep CSP keyboard and mouse behaviour.
local H = require("hud_common")
local C, F = H.C, H.F
local M = {}

-- OURS: reserve two side columns and the wider of the timing tables or banners.
function M.scale(scale, w, h)
  if w <= 0 or h <= 0 then return scale end
  return math.min(scale, w / 1440, h / 740)
end

M.resultsOffset = 246  -- room for the flag, message and both Arrange labels
-- OURS: the Leaderboard sits under the start lights and above Timing on the left; this much of the screen height
-- (at scale 1) is taken by those two, their gaps and their Arrange labels
M.leaderboardReserve = 400
function M.layout(w, h, scale)
  local s = M.scale(scale, w, h)
  local x, y = math.floor(w * 0.021), math.floor(h * 0.035)
  return {
    ["BRSCC Flags"] = { w / 2 - 310 * s, y },
    ["BRSCC Messages"] = { w / 2 - 310 * s, y + 132 * s },
    ["BRSCC Timing"] = { x, h - y - 184 * s },
    ["BRSCC Lap & sectors"] = { w - x - 304 * s, h - y - 164 * s },
    ["BRSCC Track limits & penalties"] = { w - x - 290 * s, y },
    ["BRSCC Pit board"] = { w - x - 154 * s, y + 180 * s },
    ["BRSCC Results"] = { w / 2 - 345 * s, y + M.resultsOffset * s },
    ["BRSCC Start lights"] = { x, y + 12 * s },
    ["BRSCC Leaderboard"] = { x, y + 136 * s },
  }
end

-- Reserve the same scaled space for sample labels at every CSP text size.
function M.arrangeTag(y, s)
  H.rect(0, y, 122 * s, 20 * s, C.bg)
  H.text("ARRANGE  /  SAMPLE", 14 * s, 6 * s, y + s, C.amber, F.label)
  return y + 20 * s
end

local theme = {
  Text = C.ink, TextDisabled = C.mute, FrameBg = C.strip, FrameBgHovered = C.plate,
  FrameBgActive = C.plate, CheckMark = C.white, SliderGrab = C.stripe, SliderGrabActive = C.red,
  Button = C.plate, ButtonHovered = C.stripe, ButtonActive = rgbm(0.62, 0.03, 0.12, 1),
  Header = C.strip, HeaderHovered = C.plate, HeaderActive = C.stripe, Separator = C.rule,
  Tab = C.strip, TabHovered = C.plate, TabActive = C.stripe,
}

local function banner(title, version)
  local p, w = ui.getCursor(), ui.availableSpaceX()
  if not p or not w or w < 80 then return ui.header(title) end
  local x, y = p.x, p.y
  if version then
    H.rect(x, y, w, 46, C.bg)
    H.blade(x, y, math.min(102, w * 0.25), 46, 11, C.stripe)
    H.text("BRSCC", 24, x + 17, y + 7, C.white, F.num)
    H.fit(title:upper(), 24, x + 126, y + 7, w - (w > 370 and 260 or 168), C.white, F.label)
    if w > 370 then H.text(version, 13, x + w - 44, y + 14, C.mute, F.mono, 1) end
    H.marks(x + w - 35, y, 46, 1)
    ui.dummy(vec2(w, 48))
  else
    H.rect(x, y, w, 28, C.strip)
    H.blade(x, y, 4, 28, 6, C.stripe)
    H.fit(title:upper(), 17, x + 17, y + 3, w - 28, C.title, F.label)
    ui.dummy(vec2(w, 28))
  end
end
function M.section(title) banner(title) end

function M.window(title, version, content)
  return function(dt)
    local count = 0
    local prev, alpha, oy, motion = H.ctx, H.alpha, H.oy, H.motion
    H.oy, H.alpha = 0, 1
    local ok, err = pcall(function()
      if type(ui.StyleColor) == "table" and ui.pushStyleColor and ui.popStyleColor then
        for key, value in pairs(theme) do
          local id = ui.StyleColor[key]
          if type(id) == "number" then
            ui.pushStyleColor(id, value)
            count = count + 1
          end
        end
      end
      banner(title, version)
      content(dt)
    end)
    H.ctx, H.alpha, H.oy, H.motion = prev, alpha, oy, motion
    if count > 0 then ui.popStyleColor(count) end
    if not ok then error(err, 0) end
  end
end
return M
