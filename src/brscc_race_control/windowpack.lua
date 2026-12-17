-- windowpack.lua: lay out every open app window tidily (ours and other apps'), never closing any. Pure logic.
--
-- Our HUD panels keep their Broadcast A2 spots (hud_broadcast.lua). Menus (zone = "centre": Settings, Race Control,
-- Clerk, Championship) are tiled together in the middle of the screen, where you read them. Every other window (the
-- driving apps, ours and other apps') goes round the edges, edges first. Windows never overlap. When the screen is
-- too full, the last ones may go anywhere free, and only if nothing is free do they overlap (reported).
local M = {}

-- OURS: the clear-road area, as fractions of the screen, and the gap kept between windows.
M.ROAD = { x0 = 0.25, y0 = 0.27, x1 = 0.75, y1 = 0.88 }
-- OURS: where the menus are tiled (wider than the road: four menus need far more room than half the screen)
M.MENUS = { x0 = 0.15, y0 = 0.16, x1 = 0.85, y1 = 0.99 }
-- the gap is generous: some apps (Kunos Python ones) draw a little outside the size they report
M.GAP, M.MARGIN, M.STEP = 14, 12, 8

local function overlaps(a, b, gap)
  return a[1] < b[3] + gap and b[1] < a[3] + gap and a[2] < b[4] + gap and b[2] < a[4] + gap
end

-- windows: { { name, w, h, zone = "centre"? } } to place. fixed: { { name, x, y, w, h } } already placed (our A2 panels).
-- W, H: screen size in the same units. -> { [name] = { x, y } }, and a list of names that had to overlap.
function M.pack(windows, fixed, W, H)
  local taken = {}
  for _, f in ipairs(fixed) do taken[#taken + 1] = { f.x, f.y, f.x + f.w, f.y + f.h } end
  local road = { M.ROAD.x0 * W, M.ROAD.y0 * H, M.ROAD.x1 * W, M.ROAD.y1 * H }
  local menus = { M.MENUS.x0 * W, M.MENUS.y0 * H, M.MENUS.x1 * W, M.MENUS.y1 * H }
  -- menus first (they fill the centre), then the rest tallest first, which packs columns cleanly; ties by width,
  -- then name, so the result is stable
  local order = {}
  for _, w in ipairs(windows) do order[#order + 1] = w end
  table.sort(order, function(a, b)
    if (a.zone == "centre") ~= (b.zone == "centre") then return a.zone == "centre" end
    if a.h ~= b.h then return a.h > b.h end
    if a.w ~= b.w then return a.w > b.w end
    return a.name < b.name
  end)
  -- candidate columns from the screen edges inwards (left, right, left, right ...), top to bottom in each
  local function columns(w)
    local xs, l, r = {}, M.MARGIN, W - M.MARGIN - w
    while l <= r do
      xs[#xs + 1] = l
      if r ~= l then xs[#xs + 1] = r end
      l, r = l + M.STEP, r - M.STEP
    end
    return xs
  end
  local function free(rect, avoidRoad)
    if avoidRoad and overlaps(rect, road, 0) then return false end
    for _, t in ipairs(taken) do if overlaps(rect, t, M.GAP) then return false end end
    return true
  end
  -- a menu: the first free spot inside the menu area, row by row from its top-left
  local function centreSpot(w, h)
    for y = menus[2], menus[4] - h, M.STEP do
      for x = menus[1], menus[3] - w, M.STEP do
        local rect = { x, y, x + w, y + h }
        if free(rect, false) then return rect end
      end
    end
  end
  local out, crowded = {}, {}
  for _, win in ipairs(order) do
    local w, h, spot = math.min(win.w, W - 2 * M.MARGIN), math.min(win.h, H - 2 * M.MARGIN), nil
    if win.zone == "centre" then spot = centreSpot(w, h) end
    for pass = 1, 2 do
      if spot then break end                              -- 1: keep the road clear; 2: the road area too
      for _, x in ipairs(columns(w)) do
        for y = M.MARGIN, H - M.MARGIN - h, M.STEP do
          local rect = { x, y, x + w, y + h }
          if free(rect, pass == 1) then spot = rect; break end
        end
        if spot then break end
      end
      if spot then break end
    end
    if not spot then                                -- no room at all: top-left corner, flagged as crowded
      spot = { M.MARGIN, M.MARGIN, M.MARGIN + w, M.MARGIN + h }
      crowded[#crowded + 1] = win.name
    end
    taken[#taken + 1] = spot
    out[win.name] = { spot[1], spot[2] }
  end
  return out, crowded
end

return M
