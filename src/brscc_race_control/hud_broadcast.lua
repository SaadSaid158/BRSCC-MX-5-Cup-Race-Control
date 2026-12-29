-- Broadcast A2 window chrome. Native inputs keep CSP keyboard and mouse behaviour.
local H = require("hud_common")
local C, F = H.C, H.F
local M = {}

-- OURS: keep one banner open through a burst. Player notices replace it immediately
-- and keep their eight seconds. Other news gets a reading interval and one pending
-- slot, never a backlog of instructions. News about other cars waits behind a player
-- notice and gets its own eight seconds afterwards. The full event log is separate.
M.messageLife = 8
local readTime = 2.5
local function current(g)
  local m, now = g.ticker, g.clock
  if not m then return end
  local pending = g.nextTicker
  -- a driver notice keeps its full life; other news only gets its reading interval
  local free = m.player and now - m.t >= M.messageLife or not m.player and now - m.shown >= readTime
  if pending and free then
    g.nextTicker = nil
    -- news held back by a driver notice gets its own eight seconds once shown, unless it has gone stale
    local fresh = pending.waited and now - pending.t <= 2 * M.messageLife
      or now - pending.t <= M.messageLife - readTime
    if fresh then
      if pending.waited then pending.t = now end
      pending.shown = now
      g.ticker, m = pending, pending
    end
  end
  if now - m.t < M.messageLife then return m end
  g.ticker, g.nextTicker = nil, nil
end

function M.postMessage(g, text, player, illegal, signal)
  local m, now = current(g), g.clock
  local col = illegal and C.amber or nil
  if m and m.text == text and m.col == col and m.player == player then return end
  local next = { text = text, t = now, shown = now, player = player, col = col, signal = signal,
    id = m and m.id or {} }
  -- news about others waits behind a driver notice instead of being lost
  if m and m.player and not player then next.waited = true; g.nextTicker = next; return end
  -- Local yellow and clear notices must supersede one another immediately.
  if m and not player and now - m.shown < readTime and (not signal or signal == m.signal) then
    g.nextTicker = next
  else
    -- a newer driver notice keeps news already waiting behind it; anything else replaces it
    local held = player and g.nextTicker
    if held and not held.waited then held.waited, held.t = true, now end
    g.ticker, g.nextTicker = next, held or nil
  end
end

-- What the driver reads: the same words without the rule references, which stay in the log and the reports.
function M.driverText(text)
  local out = text:gsub("%s*%b()", function(p) if p:find("^%s*%(NCR ") or p:find("^%s*%(REGS ") then return "" end end)
  return (out:gsub("%s+%- NCR .*$", ""):gsub("%s+%- REGS .*$", ""):gsub("%s+([%.,:])", "%1"))
end

function M.message(g)
  local m = current(g)
  if m then return { id = m.id, text = m.text, col = m.col, age = g.clock - m.t } end
end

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
  Text = C.ink, TextDisabled = C.mute, FrameBg = rgbm(0.15, 0.19, 0.27, 1), FrameBgHovered = rgbm(0.24, 0.30, 0.41, 1),
  Border = rgbm(0.62, 0.68, 0.78, 0.55), FrameBgActive = rgbm(0.24, 0.30, 0.41, 1), CheckMark = C.white, SliderGrab = C.stripe, SliderGrabActive = C.red,
  Button = rgbm(0.20, 0.25, 0.35, 1), ButtonHovered = C.stripe, ButtonActive = rgbm(0.62, 0.03, 0.12, 1),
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
    local count, vars = 0, 0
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
      -- solid behind the text (CSP's own window lets the HUD and the road show through), and an edge round every box and
      -- button: an unticked box couldn't be seen (seen in-game 2026-12-29)
      if ui.windowSize and ui.drawRectFilled then
        local size, top = ui.windowSize(), tonumber(ui.getScrollY and ui.getScrollY()) or 0
        if size then ui.drawRectFilled(vec2(-40, top - 40), vec2(size.x + 40, top + size.y + 40), rgbm(0.035, 0.045, 0.08, 1)) end
      end
      if type(ui.StyleVar) == "table" and ui.StyleVar.FrameBorderSize and ui.pushStyleVar and ui.popStyleVar then
        ui.pushStyleVar(ui.StyleVar.FrameBorderSize, 1)
        vars = 1
      end
      banner(title, version)
      content(dt)
    end)
    H.ctx, H.alpha, H.oy, H.motion = prev, alpha, oy, motion
    if vars > 0 then ui.popStyleVar(vars) end
    if count > 0 then ui.popStyleColor(count) end
    if not ok then error(err, 0) end
  end
end
return M
