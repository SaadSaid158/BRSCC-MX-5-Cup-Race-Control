-- Standalone HUD transition checks. Run luajit tests/broadcast.lua from the repository root.
package.path = 'src/brscc_race_control/?.lua;' .. package.path
function rgbm(r,g,b,m) return {r=r,g=g,b=b,mult=m} end
function vec2(x,y) return {x=x,y=y} end
local coords, texts
local function point(a) coords[#coords+1] = a end
local function noop() end
ui = {
  pushDWriteFont=noop, popDWriteFont=noop,
  measureDWriteText=function(t,s) return vec2(#t*s*0.53,s) end,
  dwriteDrawText=function(t,s,p,c) if c.mult > 0.01 then texts[#texts+1]=t end end,
  drawTriangleFilled=function(a,b,c) point(a);point(b);point(c) end
}
local H,P=require('hud_common'),require('hud_panels')
local function draw(scale,age,time,id)
  coords,texts={},{}
  H.now=time
  local w,h=P.messages({scale=scale,mode='practice',ticker={text='Car 158 - warning',age=age,id=id}},false)
  for _,p in ipairs(coords) do
    assert(p.x>=-0.01 and p.y>=-0.01 and p.x<=w+0.01 and p.y<=h+0.01)
  end
  assert(H.alpha==1)
  return w,h
end
for i,scale in ipairs({0.7,1,1.5,2}) do
  H.motion=true
  local w,h=draw(scale,0,0,i)
  for frame=1,480 do
    local u,v=draw(scale,frame/60,frame/60,i)
    assert(w==u and h==v)
    if frame==6 then assert(#coords==6 and #texts==0) end
    if frame==60 then assert(#texts==2 and texts[2]=='Car 158 - warning') end
    if frame==480 then assert(#coords==0 and #texts==0) end
  end
  draw(scale,0,8,i+100)
  assert(#texts==0)
  H.motion=false
  draw(scale,0,8,i+100)
  assert(#texts==2)
  assert(P.messages({mode='race',ticker={text='Car 158 - warning'}},false)==nil)
end
print('Broadcast transition checks passed at four scales')

-- Geometry is measured in each movable window's own space. Long driver names
-- may elide, but a sanction, car number or signal must never disappear.
local A = require("hud_broadcast")
-- A burst at one post must not bury the player's investigation or keep restarting the blade.
do
  local g = { clock = 0 }
  local function post(t, text, player, illegal, signal)
    g.clock = t
    A.postMessage(g, text, player, illegal, signal)
    return A.message(g)
  end
  local function at(t) g.clock = t; return A.message(g) end
  local first = post(0, "Under investigation", true)
  for i = 1, 5 do
    local msg = post(i <= 2 and 0 or i * 0.04, "Stopped car " .. i, false, false, "yellow")
    assert(msg.text == first.text and msg.id == first.id)
  end
  local penalty = post(0.3, "+5 s", true, true)
  assert(penalty.text == "+5 s" and penalty.col == H.C.amber and penalty.id == first.id)
  assert(post(0.3, "AI penalty", false, true).text == "+5 s")
  assert(at(8.29).text == "+5 s")
  -- news about others waited behind the driver's notice (the newest replaced the yellows) and now gets its 8 s
  local held = at(8.31)
  assert(held and held.text == "AI penalty" and held.id == first.id, "news lost behind a driver notice")
  assert(at(16.3).text == "AI penalty" and not at(16.32))
  -- a second driver notice keeps the news waiting behind it
  do
    local h = { clock = 0 }
    assert(A.driverText("SAFETY CAR deployed - no overtaking, close up behind it (NCR App.8 Art.2.6)")
      == "SAFETY CAR deployed - no overtaking, close up behind it")
    assert(A.driverText("Championship round: Croft. To qualifying (REGS 2.3.3).") == "Championship round: Croft. To qualifying.")
    assert(A.driverText("Incident: A / B (Post 4)") == "Incident: A / B (Post 4)")
    assert(A.driverText("X: warning - too far back (Hadley) - NCR Ch.12 App.8 2.6") == "X: warning - too far back (Hadley)")
    local function hp(t, ...) h.clock = t; A.postMessage(h, ...); return A.message(h) end
    hp(0, "Notice A", true); hp(1, "Other car", false); hp(2, "Notice B", true)
    h.clock = 9.9; assert(A.message(h).text == "Notice B")
    h.clock = 10.1; assert(A.message(h).text == "Other car", "second notice dropped waiting news")
    -- stale news (over 16 s old) is not shown
    hp(20, "Notice C", true); hp(20.5, "Old news", false)
    for t = 27, 37 do hp(t, "Notice " .. t, true) end
    h.clock = 45.1; assert(not A.message(h), "stale news shown")
  end
  local a = post(10, "One")
  for i = 1, 100 do assert(post(10 + i / 100, "Car " .. i).text == "One") end
  local nextMsg = at(12.51)
  assert(nextMsg.text == "Car 100" and nextMsg.id == a.id)
  assert(not at(19), "delayed news must expire eight seconds after the event")
  local b = post(20, "One")
  assert(b.id ~= a.id)
  assert(post(20.1, "One").age > 0, "duplicate restarted the clock")
  assert(post(20.2, "Yellow", false, false, "yellow").text == "Yellow")
  post(20.3, "Another incident", false, false, "yellow")
  assert(post(20.4, "Clear", false, false, "green").text == "Clear")
  assert(at(23).text == "Clear", "superseded yellow replayed")
  assert(not A.message({ clock = 0 }))
  -- New player messages faster than the intro must not keep it blank.
  H.resetMotion()
  H.motion = true
  local live = { clock = 0 }
  for i = 0, 20 do
    live.clock = i / 10
    A.postMessage(live, "Notice " .. i, true)
    coords, texts, H.now = {}, {}, live.clock
    P.messages({scale = 1, mode = "practice", ticker = A.message(live)})
    if i >= 6 then assert(texts[2] == "Notice " .. i) end
  end
  H.resetMotion()
  print("Broadcast bursts, priority, duplicates and expiry checked")
end
local function corners(a, b) point(a); point(b) end
ui.drawRectFilled, ui.drawRect, ui.drawImage = corners, corners, function(_, a, b) corners(a, b) end
ui.drawCircleFilled = function(c, r) corners(vec2(c.x - r, c.y - r), vec2(c.x + r, c.y + r)) end
ui.drawQuadFilled = function(a, b, c, d) corners(a, b); corners(c, d) end
ui.dwriteDrawText = function(t, size, pos, colour)
  if colour.mult > 0.01 then texts[#texts + 1] = t end
  point(pos)
  point(vec2(pos.x + ui.measureDWriteText(t, size).x, pos.y + 1.12 * size))
end
local function render(key, v, arrange)
  H.ctx, H.motion, H.alpha, H.oy = v, false, 1, 0
  coords, texts = {}, {}
  local w, h = P[key](v, arrange)
  assert(w and h and #coords > 0, key)
  if arrange then
    h = A.arrangeTag(h, v.scale)
    assert(texts[#texts] == "ARRANGE  /  SAMPLE")
  end
  for _, pt in ipairs(coords) do
    assert(pt.x >= -0.1 and pt.y >= -0.1 and pt.x <= w + 0.1 and pt.y <= h + 0.1,
      ("%s: %.1f %.1f outside %.1f x %.1f"):format(key, pt.x, pt.y, w, h))
  end
  return table.concat(texts, "|"), w, h
end

-- Long rulings retain their wording and a uniform type size across all three lines.
do
  local ruling = "Incident Driver 12 / Driver 20 (Post 6): racing incident, no further action - side by side, both on the move"
  local drawText = ui.dwriteDrawText
  local bodySize, previousBottom
  ui.dwriteDrawText = function(t, size, pos, colour)
    if t ~= "RACE CONTROL" then
      assert(not bodySize or math.abs(size - bodySize) < 0.01)
      assert(pos.x >= 221 * H.ctx.scale and pos.x + ui.measureDWriteText(t, size).x <= 560 * H.ctx.scale + 0.01)
      assert(pos.y >= previousBottom)
      bodySize, previousBottom = size, pos.y + 1.2 * size
    end
    drawText(t, size, pos, colour)
  end
  for _, s in ipairs({0.6, 1, 1.5, 2}) do
    bodySize, previousBottom = nil, 0
    local _, w, h = render("messages", { scale = s, mode = "practice", ticker = { text = ruling } })
    assert(#texts == 4 and table.concat(texts, " ", 2) == ruling)
    assert(w == 620 * s and h == 88 * s)
  end
  ui.dwriteDrawText = drawText
end

local panels = {
  flags = "Flags", messages = "Messages", strip = "Lap & sectors", record = "Track limits & penalties",
  timing = "Timing", pitBoard = "Pit board", results = "Results", start = "Start lights", leaderboard = "Leaderboard"
}
for _, screen in ipairs({ {1280, 720}, {1600, 900}, {2240, 1400}, {3440, 1440} }) do
  for _, scale in ipairs({0.6, 1, 1.25, 1.5}) do
    local W, Y = screen[1], screen[2]
    local layout = A.layout(W, Y, scale)
    local v = { scale = A.scale(scale, W, Y), mode = "practice", H = Y, W = W, t = 1,
      strip = { me = 0, posts = { {from = 0.2}, {from = 0.99} },
        segs = { {level = 2}, {level = 1} }, cars = { {s = 1} }, postName = "Post 6" },
      race = {pos = 25, total = 32, aheadName = "ALEXANDER VAN DER HOOGENBAND",
        aheadNo = "158", ahead = {lapsDown = 2}, behind = {value = 0.57},
        lapText = "LAP 15 / 24", subText = "Qualifying · 12:38 left", last = "1:32.119", best = "1:29.013"},
      record = {tl = 5, timePen = 15, dtLapsLeft = 1, tlText = "5 of 6 · next: BLACK FLAG (after the line)"} }
    local boxes = {}
    for key, title in pairs(panels) do
      local _, w, h = render(key, v, true)
      local pos = layout["BRSCC " .. title]
      local x, y = pos[1], pos[2]
      assert(x >= 0 and y >= 0 and x + w <= W and y + h <= Y, title)
      for other, b in pairs(boxes) do
        assert(x >= b[3] or y >= b[4] or x+w <= b[1] or y+h <= b[2], title .. " overlaps " .. other)
      end
      boxes[title] = {x, y, x+w, y+h}
    end
    assert(render("record", v):find("DRIVE-THROUGH / 1 LAP LEFT", 1, true))
    assert(render("timing", v):find("158", 1, true))
    -- the Leaderboard: a full 32-car field still fits beside the other windows; DSQ and pit shown
    local rows = {}
    for k = 1, 32 do rows[k] = { id = k, pos = k, no = tostring(100 + k), name = "DRIVER " .. k, gap = "+0.500", me = k == 25 } end
    rows[3].pen, rows[7].pit, rows[7].gap = "DSQ", true, "PIT"
    v.board = { title = "RACE 2", sub = "LAP 15 / 24", rows = rows }
    local lt, lw, lh = render("leaderboard", v)
    assert(lt:find("DRIVER 32", 1, true) and lt:find("DSQ", 1, true) and lt:find("PIT", 1, true))
    local lp = layout["BRSCC Leaderboard"]
    local tp = layout["BRSCC Timing"]
    assert(lp[2] + lh <= tp[2], ("leaderboard runs into Timing at %dx%d scale %.2f"):format(W, Y, scale))
    v.board = nil
    assert(render("strip", v):find("1:29.013", 1, true))
    v.mode, v.pitBoard = "race", {l1 = "P1", l3 = "L9"}
    assert(render("pitBoard", v):find("L9", 1, true))
    v.board = { title = "RACE", rows = { { id = 1, pos = 1, name = "X" } } }
    for _, key in ipairs({"messages", "timing", "strip", "record", "leaderboard"}) do assert(P[key](v, false) == nil) end
    v.board = nil
    v.globalFlag = { lamps = {"yellow","sc"}, title = "SAFETY CAR IN THIS LAP", inLap = true }
    assert(render("flags", v):find("SAFETY CAR IN THIS LAP", 1, true))
    v.globalFlag = { lamps = {"bw"}, number = "158", title = "BLACK / WHITE" }
    assert(render("flags", v):find("158", 1, true))
  end
end
local pushes = 0
ui.getCursor, ui.availableSpaceX, ui.dummy = function() return vec2(4, 8) end, function() return 440 end, noop
ui.StyleColor = {Text = 0, Button = 21, TabActive = 35}
ui.pushStyleColor = function() pushes = pushes + 1 end
ui.popStyleColor = function(n) pushes = pushes - n end
local seen
local window = A.window("Clerk of the Course", "test", function() seen = pushes; error("test cleanup") end)
assert(not pcall(window) and seen == 3 and pushes == 0)
print("Broadcast layout, content and style checks passed at 16 screen/scale combinations")

-- During P10 -> P9 the outgoing digits and the field size are visible together.
do
  local drawText = ui.dwriteDrawText
  local right, totalX, totalEnd, subX
  ui.dwriteDrawText = function(t, size, pos, c)
    if c.mult > 0.01 then
      if t:match("^P%d+$") then right = math.max(right, pos.x + ui.measureDWriteText(t, size).x) end
      if t == "/ 32" then totalX, totalEnd = pos.x, pos.x + ui.measureDWriteText(t, size).x end
      if t:match("^QUALIFYING") then subX = pos.x end
    end
  end
  ui.pushClipRect, ui.popClipRect = noop, noop
  for _, s in ipairs({0.6, 1, 1.5, 2}) do
    H.resetMotion()
    H.motion, H.alpha, H.oy = true, 1, 0
    for frame = 0, 20 do
      H.now, right, totalX = frame / 60, 0, nil
      P.timing({scale = s, mode = "practice", race = {pos = frame == 0 and 10 or 9, total = 32, subText = "Qualifying · 19:15 left"}})
      assert(subX and subX >= totalEnd + 10 * s, "the session text runs into the field size")
      assert(totalX and totalX >= right + 4 * s, "position rolls over the field size")
    end
  end
  ui.dwriteDrawText, ui.pushClipRect, ui.popClipRect = drawText, nil, nil
  H.resetMotion()
end

-- Leaderboard: a car that gains a place slides up over 0.45 s (green arrow), the one it passed slides down (red);
-- Reduce Motion puts them in their new rows at once
do
  local ys
  ui.dwriteDrawText = function(t, size, pos, colour) if colour.mult > 0.01 then ys[t] = pos.y end end
  local greens, reds
  ui.drawTriangleFilled = function(a, b, c, col)
    if col.g > 0.6 and col.r < 0.3 then greens = greens + 1 elseif col.r > 0.9 and col.g < 0.3 then reds = reds + 1 end
  end
  local function frame(rows, t, motion)
    ys, greens, reds = {}, 0, 0
    H.ctx, H.motion, H.alpha, H.oy, H.now = {}, motion, 1, 0, t
    P.leaderboard({ scale = 1, mode = "practice", board = { title = "RACE 1", rows = rows } }, false)
    return ys
  end
  local A1 = { id = 1, pos = 1, name = "ALPHA", gap = "LEADER" }
  local B2 = { id = 2, pos = 2, name = "BRAVO", gap = "+0.500" }
  local before = frame({ A1, B2 }, 10, true)
  local rowGap = before["BRAVO"] - before["ALPHA"]
  assert(rowGap > 0)
  local swapped = { { id = 2, pos = 1, name = "BRAVO", gap = "LEADER" }, { id = 1, pos = 2, name = "ALPHA", gap = "+0.100" } }
  frame(swapped, 10.0, true)                       -- the swap is seen here, the slide starts
  local mid = frame(swapped, 10.2, true)
  assert(mid["BRAVO"] < before["BRAVO"] and mid["BRAVO"] > before["ALPHA"], "BRAVO not sliding up mid-way")
  assert(mid["ALPHA"] > before["ALPHA"] and mid["ALPHA"] < before["BRAVO"], "ALPHA not sliding down mid-way")
  assert(greens >= 1 and reds >= 1, "no gained / lost arrows")
  local done = frame(swapped, 10.5, true)
  assert(math.abs(done["BRAVO"] - before["ALPHA"]) < 0.01 and math.abs(done["ALPHA"] - before["BRAVO"]) < 0.01, "slide not finished")
  P.resetMotion()
  frame({ A1, B2 }, 20, false)
  local snap = frame(swapped, 20.1, false)
  assert(math.abs(snap["BRAVO"] - before["ALPHA"]) < 0.01, "Reduce Motion should not slide")
  print("Leaderboard slide and arrows checked; Reduce Motion snaps")
  -- The change arrow ends at x=23. Two-digit positions must leave a gutter.
  local previous = ui.dwriteDrawText
  ui.dwriteDrawText = function(t, size, pos, colour)
    if t == "10" or t == "11" then assert(pos.x >= 24.99, "leaderboard position on top of arrow") end
    previous(t, size, pos, colour)
  end
  P.resetMotion()
  frame({ { id = 1, pos = 10, name = "ALPHA" }, { id = 2, pos = 11, name = "BRAVO" } }, 30, true)
  frame({ { id = 2, pos = 10, name = "BRAVO" }, { id = 1, pos = 11, name = "ALPHA" } }, 30.1, true)
  assert(greens == 1 and reds == 1)
  ui.dwriteDrawText = previous
end
