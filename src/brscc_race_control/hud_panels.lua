-- hud_panels.lua: the HUD, one function per movable CSP window. Each draws from (0, 0) and
-- returns its size (or nothing when it has nothing to show). The view table comes from
-- buildView() in brscc_race_control.lua.
--
-- Modes: "practice" shows everything (for learning); "race" is what a real BRSCC driver gets:
-- the flag at the post, boards at the line, a pit board once a lap. No live timing, no overview.
-- `arrange` draws every panel with sample content so the driver can place them.
local H = require("hud_common")
local LP = require("lightpanels")
local C, F = H.C, H.F

local M = {}

-- sample content for arrange mode
local DEMO = {
  flag = { lamps = { "yellow", "yellow" }, title = "DOUBLE YELLOW", line1 = "Slow · be ready to stop · NO OVERTAKING",
    line2 = "Post 4 · incident 180 m ahead", post = 4 },
  ticker = { text = "Car 7 passed car 3 under yellow (Post 4) - give the place back" },
  race = { pos = 4, total = 10, lapText = "LAP 7 / 10", subText = "4 laps to go", aheadName = "ANEMA",
    ahead = { value = 0.84 }, aheadNo = "83", behindNo = "21", behindName = "KOLDERS", behind = { value = 1.2 }, last = "1:15.402", best = "1:15.118" },
  record = { tl = 2, tlText = "2 of 6 · next: +5 s", timePen = 0 },
  pit = { "P4", "-0.8", "L3" },
  results = { title = "RACE 1", sub = "PROVISIONAL · 10 LAPS",
    rows = {
      { pos = "1", no = "83", name = "VINCENT ANEMA", laps = 10, time = "14:26.118", pen = "", pts = "100" },
      { pos = "2", no = "21", name = "BRUCE DAHLGREN", laps = 10, time = "+1.904", pen = "", pts = "99" },
      { pos = "3", no = "01", name = "SAAD SAID", laps = 10, time = "+6.233", pen = "+5 s", pts = "96" },
      { pos = "NC", no = "06", name = "MAURO ROCCA", laps = 7, time = "-", pen = "", pts = "0", muted = true },
    },
    note = "FASTEST VALID LAP · DAHLGREN 1:25.380 (+1)",
    standings = { { "V. ANEMA", 198 }, { "S. SAID", 194 }, { "B. DAHLGREN", 193 } }, standingsNote = "AFTER RACE 2 OF 3" },
}

-- ── flags ─────────────────────────────────────────────────────────────────────────────────
-- a new signal drops in (boards unfold, words follow, a short flash); a cleared one fades out over 0.3 s
local last = { f = nil, goneAt = nil }
function M.flags(v, arrange)
  local f
  if v.mode == "race" then f = v.postFlag or v.lineBoard or v.finish else f = v.finish or v.flag end
  f = v.globalFlag or f
  if not f and arrange then f = DEMO.flag end
  if f and v.lightPanels then f = LP.signal(f) end   -- NCR App.8 1.1: panels first, the marshal's flag marks the spot
  local fade = 1
  if f then last.f, last.goneAt = f, nil
  elseif last.f and H.motion then
    last.goneAt = last.goneAt or H.now
    fade = 1 - H.prog(H.now - last.goneAt, 0.3)
    if fade <= 0 then last.f = nil; return end
    f = last.f
  else return end
  local key = f.title .. "|" .. table.concat(f.lamps, ",")
  local base = H.alpha
  H.alpha = base * fade
  local w, h = H.flagStation(f, v.scale, v.t, H.since("flag", key))
  if f == DEMO.flag then H.sample(w) end
  H.alpha = base
  return w, h
end

-- ── the lap as a strip of marshal sectors ────────────────────────────────────────────────
function M.strip(v, arrange)
  if v.mode == "race" and not arrange then return end
  local s, st = v.scale, v.strip
  local w, pad = 640 * s, 12 * s
  local h = 64 * s
  H.panel(w, h, "LAP & SECTORS")
  local bx, bw, by, bh = pad, w - 2 * pad, 26 * s, 10 * s
  if st.postName then H.text(st.postName:upper(), 14 * s, pad, 6 * s, C.mute, F.label) end
  H.text("S/F", 13 * s, w - pad, 6 * s, C.mute, F.label, 1)
  local posts = st.posts
  local function segCol(seg)
    if seg.level > 0 then return C.yellow elseif seg.green then return C.green end
    return C.seg      -- frosted glass swallows a 10% segment
  end
  for k = 1, #posts do
    local a = posts[k].from
    local b = (k < #posts) and posts[k + 1].from or 1
    local seg = st.segs[k]
    local x0, x1 = bx + a * bw + 1 * s, bx + b * bw - 1 * s
    -- a sector that changes signal fills with the new colour from its start; waved yellows breathe gently
    local col = segCol(seg)
    local fill = H.prog(H.since("seg" .. k, seg.level * 2 + (seg.green and 1 or 0)), 0.3)
    if fill < 1 then H.rect(x0, by, x1 - x0, bh, C.seg) end
    if seg.level > 0 then col = rgbm(col.r, col.g, col.b, 0.72 + 0.28 * H.pulse(0.9)) end
    H.rect(x0, by, (x1 - x0) * fill, bh, col, H.inner(3))
    if seg.level == 2 then                        -- double yellow: cut with black hatching
      local xx = x0
      while xx < x1 do H.rect(xx, by, math.min(3 * s, x1 - xx), bh, C.black); xx = xx + 8 * s end
    end
  end
  if posts[1] and posts[1].from > 0 then          -- the last sector wraps over the line
    H.rect(bx, by, posts[1].from * bw - 1 * s, bh, segCol(st.segs[#posts]), H.inner(3))
  end
  for _, c in ipairs(st.cars) do                  -- every other car: a tick under the bar
    H.rect(bx + c.s * bw - 1 * s, by + bh + 4 * s, 2 * s, 8 * s, c.hazard and C.red or C.car, H.inner(1))
  end
  local mx = bx + st.me * bw                      -- you: a marker above the bar
  H.tri({ mx - 6 * s, by - 9 * s }, { mx + 6 * s, by - 9 * s }, { mx, by - 1 * s }, C.timing)
  return w, h
end

-- ── race control messages ────────────────────────────────────────────────────────────────
function M.messages(v, arrange)
  if v.mode == "race" and not arrange then return end
  local tk = v.ticker or (arrange and DEMO.ticker)
  if not tk then return end
  local s, base = v.scale, H.alpha
  local tag, size = "RACE CONTROL", 17 * s
  local tw = H.measure(tk.text, size)
  local tagW = H.measure(tag, 15 * s, F.num) + 32 * s
  local h, lean = 42 * s, 10 * s
  local span = tagW + tw + 62 * s
  local w = span + lean
  -- Stable full-size window. UI time animates entry even while AC is paused.
  -- A new ticker timestamp also restarts identical consecutive announcements.
  local age = H.since("ticker", tk.id or tk.text)
  local left = 8 - (tk.age or 0)
  local function step(delay, duration, tail, close)
    if not H.motion or tk == DEMO.ticker then return 1 end
    return math.min(H.prog(age - delay, duration), H.prog(left - tail, close, H.ease.inout))
  end
  local rise, open = step(0, 0.14, 0, 0.13), step(0.135, 0.46, 0.09, 0.29)
  local dx = (span - 4 * s) * (1 - open) * 0.5
  local col = tk.col or C.stripe
  if open > 0 then
    H.blade(dx, 0, span - 2 * dx, h, lean, rgbm(0.045, 0.064, 0.105, 0.97))
    H.blade(dx, h - 2 * s, span - 2 * dx, 2 * s, 0, col)
  end
  H.blade(dx + lean * (1 - rise) * 0.5, h * (1 - rise) * 0.5, 4 * s, h * rise, lean * rise, col)
  if open > 0 then
    local cover = math.min(tagW, span - dx) - dx
    H.blade(dx, 0, cover, h, lean, col)
    for j = 1, 3 do
      local px = span - j * 6 * s
      if px + 4 * s <= span - dx then H.blade(px, 0, 4 * s, h, lean, col) end
    end
    -- Reveal intact text inside the opening edges, with no clipping API dependency.
    if dx <= 10 * s then
      H.alpha = base * step(0.32, 0.22, 0.35, 0.14) * (1 - dx / (10 * s))
      H.text(tag, 15 * s, (tagW + lean) / 2, 11 * s, tk.col and C.black or C.white, F.num, 0.5)
      H.text(tk.text, size, tagW + 18 * s, 10 * s, C.ink)
    end
  end
  H.alpha = base
  if tk == DEMO.ticker then H.sample(w) end
  return w, h
end

-- ── position and gaps, timing-screen style ───────────────────────────────────────────────
-- gaps glide to each new reading instead of jumping (display only; the timing itself is untouched)
local glide = {}
local function smooth(key, target, t)
  local gl = glide[key]
  if not target then glide[key] = nil; return nil end
  if not gl or math.abs(target - gl.v) > 3 or t < gl.t then gl = { v = target, t = t }; glide[key] = gl end
  local dt = math.max(0, t - gl.t)
  gl.v = gl.v + (target - gl.v) * math.min(1, dt * 6)
  gl.t = t
  return gl.v
end

local function gapText(g, sign, key, t)
  if not g then if key then smooth(key, nil) end; return "" end
  if g.lapsDown then return ("%d LAP%s"):format(g.lapsDown, g.lapsDown > 1 and "S" or "") end
  local val = key and smooth(key, g.value, t or 0) or g.value
  return sign .. ("%.2f"):format(val)
end

local posPrev
function M.timing(v, arrange)
  if v.mode == "race" and not arrange then return end
  local r = (arrange and not v.race) and DEMO.race or v.race
  if not r then return end
  local s = v.scale
  local w, pad, rowH = 300 * s, 14 * s, 30 * s
  local headH = 62 * s
  local rows = {
    r.leader and { "AHEAD", "LEADER", "" } or { "AHEAD", (r.aheadName or ""):upper(), gapText(r.ahead, "-", "a", v.t), r.aheadNo },
    { "BEHIND", (r.behindName or ""):upper(), gapText(r.behind, "+", "b", v.t), r.behindNo },
    { "LAST", "", r.last or "-" },
    { "BEST", "", r.best or "-" },
  }
  local h = headH + #rows * rowH + 8 * s
  H.panel(w, h, "TIMING")
  if r.pos then
    local pw = H.measure("P" .. r.pos, 48 * s, F.num)
    H.roll("pos", "P" .. r.pos, 48 * s, pad, 2 * s, C.timing, F.num)
    H.text("/" .. (r.total or "-"), 20 * s, pad + pw + 3 * s, 26 * s, C.mute, F.label)
    -- a place gained or lost: a small arrow beside the position for 2.5 s, fading out
    posPrev = posPrev or { v = r.pos }
    if r.pos ~= posPrev.v then posPrev.dir, posPrev.v = (r.pos < posPrev.v) and 1 or -1, r.pos end
    local age = H.since("posDir", r.pos)
    if posPrev.dir and age < 2.5 then
      local a0 = H.alpha; H.alpha = a0 * (1 - H.prog(age - 1.8, 0.7))
      local ax, ay, sz = pad + pw + 8 * s, 10 * s, 7 * s
      if posPrev.dir > 0 then H.tri({ ax, ay + sz }, { ax + 2 * sz, ay + sz }, { ax + sz, ay }, C.green)
      else H.tri({ ax, ay }, { ax + 2 * sz, ay }, { ax + sz, ay + sz }, C.red) end
      H.alpha = a0
    end
  end
  H.roll("lap", r.lapText or "", 24 * s, w - pad, 8 * s, C.ink, F.num, 1)
  if r.subText then H.text(r.subText:upper(), 13 * s, w - pad, 36 * s, C.mute, F.label, 1) end
  local y = headH
  for k, row in ipairs(rows) do
    if k % 2 == 1 then H.rect(0, y, w, rowH, C.row) end
    if row[1] == "LAST" then                      -- a new lap time lights its row briefly
      local glow = 1 - H.prog(H.since("lastLap", row[3]), 1.2)
      if glow > 0 and row[3] ~= "-" then H.rect(0, y, w, rowH, rgbm(1, 1, 1, 0.14 * glow)) end
    end
    H.text(row[1], 13 * s, pad, y + 8 * s, C.mute, F.label)
    local nx = pad + 58 * s
    if row[4] then nx = nx + H.plate(row[4], nx, y + 6 * s, rowH - 12 * s) + 6 * s end
    H.text(row[2], 17 * s, nx, y + 5 * s, C.ink)
    if row[1] == "LAST" or row[1] == "BEST" then H.roll("t" .. row[1], row[3], 20 * s, w - pad, y + 3 * s, C.ink, F.num, 1)
    else H.text(row[3], 20 * s, w - pad, y + 3 * s, C.ink, F.num, 1) end
    y = y + rowH
  end
  if r == DEMO.race then H.sample(w) end
  return w, h
end

-- ── the driver's record: track limits and penalties ──────────────────────────────────────
function M.record(v, arrange)
  if v.mode == "race" and not arrange then return end
  local rc = (arrange and (v.record.tl or 0) == 0 and (v.record.timePen or 0) == 0) and DEMO.record or v.record
  local s = v.scale
  local w, pad = 300 * s, 14 * s
  local lines = {}
  if (rc.timePen or 0) > 0 then lines[#lines + 1] = { ("+%d S TIME PENALTY"):format(rc.timePen), C.amber } end
  if rc.dtLapsLeft then
    lines[#lines + 1] = { ("DRIVE-THROUGH · %d LAP%s TO SERVE"):format(rc.dtLapsLeft, rc.dtLapsLeft == 1 and "" or "S"), C.red }
  end
  if rc.dsq then lines[#lines + 1] = { "DISQUALIFIED", C.red } end
  if #lines == 0 then lines[1] = { "NONE", C.mute } end
  local h = (96 + 24 * #lines) * s
  H.panel(w, h, "TRACK LIMITS & PENALTIES")
  H.text("TRACK LIMITS", 13 * s, pad, 10 * s, C.mute, F.label)
  local pipW = (w - 2 * pad - 5 * 4 * s) / 6
  for k = 1, 6 do
    local col = C.seg
    if k <= (rc.tl or 0) then col = (k >= 5) and C.red or C.amber end
    local px = pad + (k - 1) * (pipW + 4 * s)
    H.rect(px, 30 * s, pipW, 6 * s, C.seg)
    if k <= (rc.tl or 0) then
      -- a new strike fills its pip and flares once
      local age = H.since("tlPip" .. k, true)
      H.rect(px, 30 * s, pipW * H.prog(age, 0.25), 6 * s, col, H.inner(3))
      local flare = 1 - H.prog(age, 0.6)
      if flare > 0 then H.rect(px - 2 * s, 28 * s, pipW + 4 * s, 10 * s, rgbm(col.r, col.g, col.b, 0.35 * flare)) end
    else H.forget("tlPip" .. k) end
  end
  H.text(rc.tlText or "", 16 * s, pad, 42 * s, rc.tlSevere and C.red or ((rc.tl or 0) > 0 and C.amber or C.ink))
  H.hline(pad, 68 * s, w - 2 * pad)
  H.text("PENALTIES", 13 * s, pad, 74 * s, C.mute, F.label)
  local y = 92 * s
  for k, l in ipairs(lines) do
    local p = H.prog(H.since("pen" .. k, l[1]), 0.3)
    local a0 = H.alpha; H.alpha = a0 * p
    H.text(l[1], 17 * s, pad + (1 - p) * 12 * s, y, l[2], F.label)
    H.alpha = a0
    y = y + 24 * s
  end
  if rc == DEMO.record then H.sample(w) end
  return w, h
end

-- ── pit board, once a lap on the main straight (race mode) ───────────────────────────────
function M.pitBoard(v, arrange)
  local pb = v.mode == "race" and v.pitBoard
  local lines
  if pb then lines = {} for _, l in ipairs({ pb.l1, pb.l2, pb.l3 }) do if l then lines[#lines + 1] = l end end
  elseif arrange then lines = DEMO.pit end
  if not lines then return end
  local w, h = H.pitBoard(lines, v.scale)
  if lines == DEMO.pit then H.sample(w, C.black) end
  return w, h
end

-- ── the start gantry: the boards, then the red lights on together and out together (NCR App.6 6.13-6.14) ──
local DEMO_START = { board = "5 SEC", lights = "red" }
function M.start(v, arrange)
  local st = v.start or (arrange and DEMO_START)
  if not st then return end
  local s = v.scale
  local n, lamp, gap, pad = 5, 26 * s, 8 * s, 14 * s
  local w = pad * 2 + n * lamp + (n - 1) * gap
  local boardH = 26 * s
  local h = pad + boardH + 10 * s + lamp + pad
  H.panel(w, h, "START")
  local label = st.lights == "out" and "GO" or (st.greenLap and "GREEN FLAG LAP") or st.board
  if label then
    -- each new board is turned to face the grid (a quick flip), GO pops in
    local age = H.since("startBoard", label)
    local p = label == "GO" and H.prog(age, 0.35, H.ease.back) or H.prog(age, 0.28, H.ease.out)
    local bw = math.max(80 * s, H.measure(label, 18 * s, F.num) + 20 * s)
    local onBoard = st.board and st.lights ~= "out"           -- a board held up (OURS: drawn white, black letters)
    local bh = boardH * math.max(0.02, math.min(1.08, p))
    local by = pad + (boardH - bh) / 2
    H.rect((w - bw) / 2, by, bw, bh, onBoard and C.white or C.row)
    if p > 0.5 then
      local a0 = H.alpha; H.alpha = a0 * math.min(1, (p - 0.5) * 2)
      H.text(label, 18 * s, w / 2, pad + 1 * s, onBoard and C.black or (st.lights == "out" and C.green or C.ink), F.num, 0.5)
      H.alpha = a0
    end
  end
  local y = pad + boardH + 10 * s
  H.rect(pad - 6 * s, y - 6 * s, w - 2 * pad + 12 * s, lamp + 12 * s, C.black)
  -- the reds come up together over ~0.1 s with a soft glow; lights out is instant, as it is at the track
  local on = st.lights == "red" and H.prog(H.since("startRed", true), 0.1) or 0
  if st.lights ~= "red" then H.forget("startRed") end
  for k = 0, n - 1 do
    local cx, cy = pad + k * (lamp + gap) + lamp / 2, y + lamp / 2
    H.circle(cx, cy, lamp / 2, rgbm(0.18, 0.18, 0.2, 1))
    if on > 0 then
      H.circle(cx, cy, lamp / 2 + 4 * s, rgbm(1, 0.15, 0.1, 0.18 * on))
      H.circle(cx, cy, lamp / 2, rgbm(0.95, 0.13, 0.12, on))
      H.circle(cx - lamp * 0.14, cy - lamp * 0.14, lamp * 0.14, rgbm(1, 0.7, 0.65, 0.35 * on))
    end
  end
  if st == DEMO_START then H.sample(w) end
  return w, h
end

-- ── results: the session's classification, and the meeting standings beside it ──────────
function M.results(v, arrange)
  local rs = v.results or (arrange and DEMO.results)
  if not rs then return end
  local s = v.scale
  local pad, rowH = 14 * s, 22 * s
  local cols = { { "POS", 34 }, { "NO", 36 }, { "DRIVER", 160 }, { "LAPS", 40, 1 }, { "TIME / GAP", 92, 1 }, { "PEN", 52, 1 }, { "PTS", 40, 1 } }
  local tableW = 0
  for _, c in ipairs(cols) do tableW = tableW + c[2] * s end
  local standW = rs.standings and 190 * s or 0
  local w = pad + tableW + (rs.standings and (18 * s + standW) or 0) + pad
  local nRows = math.max(#rs.rows, rs.standings and #rs.standings or 0)
  local h = 40 * s + (nRows + 1) * rowH + (rs.note and 24 * s or 8 * s) + 8 * s
  H.panel(w, h, "RESULTS")
  H.text(rs.title, 22 * s, pad, 6 * s, C.ink, F.num)
  if rs.sub then H.text(rs.sub, 12 * s, pad + tableW, 14 * s, C.mute, F.label, 1) end
  local y = 40 * s
  local x = pad
  for _, c in ipairs(cols) do
    H.text(c[1], 11 * s, c[3] and (x + c[2] * s - 6 * s) or (x + 6 * s), y + 5 * s, C.mute, F.label, c[3] and 1 or 0)
    x = x + c[2] * s
  end
  y = y + rowH
  -- new results: the rows cascade in, 35 ms apart
  local rage = H.since("results", (rs.title or "") .. (rs.sub or "") .. #rs.rows)
  local a0 = H.alpha
  for k, r in ipairs(rs.rows) do
    local rp = H.prog(rage - (k - 1) * 0.035, 0.3)
    H.alpha = a0 * rp
    if k % 2 == 1 then H.rect(pad, y, tableW, rowH, C.row, H.inner(7)) end
    local vals = { r.pos, r.no or "", r.name, tostring(r.laps), r.time, r.pen, r.pts }
    x = pad
    for i, c in ipairs(cols) do
      local col = r.muted and C.mute or C.ink
      if i == 1 and r.dsq then col = C.red end
      if i == 6 and r.pen ~= "" then col = r.dsq and C.red or C.amber end
      local font = (i == 1 or i == 2 or i == 5 or i == 7) and F.num or F.body
      if i == 2 and r.no then H.plate(r.no, x + 4 * s, y + 3 * s, rowH - 6 * s)
      else H.text(vals[i] or "", 15 * s, c[3] and (x + c[2] * s - 6 * s) or (x + 6 * s), y + 2 * s, col, font, c[3] and 1 or 0) end
      x = x + c[2] * s
    end
    y = y + rowH
  end
  H.alpha = a0
  if rs.note then H.text(rs.note, 11 * s, pad, y + 8 * s, C.mute, F.label) end
  if rs.standings then
    local sx = pad + tableW + 18 * s
    H.rect(sx - 9 * s, 10 * s, 1, h - 20 * s, C.rule)
    H.text("MEETING", 22 * s, sx, 6 * s, C.ink, F.num)
    local sy = 40 * s + rowH
    H.text("PTS", 11 * s, sx + standW - 6 * s, 40 * s + 5 * s, C.mute, F.label, 1)
    for k, st in ipairs(rs.standings) do
      if k % 2 == 1 then H.rect(sx, sy, standW, rowH, C.row, H.inner(7)) end
      H.text(tostring(k), 15 * s, sx + 6 * s, sy + 2 * s, C.ink, F.num)
      H.text(st[1], 15 * s, sx + 28 * s, sy + 2 * s, C.ink)
      H.text(tostring(st[2]), 15 * s, sx + standW - 6 * s, sy + 2 * s, C.ink, F.num, 1)
      sy = sy + rowH
    end
    if rs.standingsNote then H.text(rs.standingsNote, 11 * s, sx, h - 24 * s, C.mute, F.label) end
  end
  if rs == DEMO.results then H.sample(w) end
  return w, h
end

-- ── the Championship window's standings, drawn in the HUD's style (drawn from y0 in the window) ──────────────────
-- rows: { { pos, name, tags, points, net, pp, wins, move (+n gained / -n lost / 0), me } }; heads: column titles.
function M.standings(rows, heads, s, y0, width)
  s = s or 1
  local pad, rowH = 12 * s, 24 * s
  local cols = { { 40, 1 }, { 0, 0 }, { 72, 1 }, { 66, 1 }, { 76, 1 }, { 54, 1 }, { 60, 0.5 } }
  local fixed = 0
  for k, c in ipairs(cols) do if k ~= 2 then fixed = fixed + c[1] * s end end
  local w = math.max(width or 0, 560 * s)
  cols[2][1] = (w - 2 * pad - fixed) / s
  local h = 28 * s + #rows * rowH + 8 * s
  H.oy = y0
  H.rect(0, 0, w, h, C.bg)
  H.rect(0, 0, w, 26 * s, C.strip)
  H.rect(0, 24 * s, w, 2 * s, C.stripe)
  local x = pad
  for k, c in ipairs(cols) do
    local cw = c[1] * s
    local ax = c[2] == 1 and (x + cw - 6 * s) or (c[2] == 0.5 and (x + cw / 2) or (x + 6 * s))
    H.text(heads[k] or "", 12 * s, ax, 6 * s, C.title, F.label, c[2])
    x = x + cw
  end
  local y = 28 * s
  for i, r in ipairs(rows) do
    if i % 2 == 1 then H.rect(0, y, w, rowH, C.row) end
    if r.me then H.rect(0, y, 3 * s, rowH, C.stripe) end
    x = pad
    local vals = { tostring(r.pos), r.name, tostring(r.points), tostring(r.net), tostring(r.pp or ""), tostring(r.wins or "") }
    for k = 1, 6 do
      local cw, al = cols[k][1] * s, cols[k][2]
      local ax = al == 1 and (x + cw - 6 * s) or (x + 6 * s)
      local font = (k == 1 or k == 3) and F.num or F.body
      H.text(vals[k], 15 * s, ax, y + 3 * s, r.me and rgbm(0.55, 0.8, 1, 1) or C.ink, font, al)
      if k == 2 and r.tags and r.tags ~= "" then
        H.text(r.tags, 11 * s, x + 6 * s + H.measure(r.name, 15 * s) + 8 * s, y + 6 * s, C.mute, F.label)
      end
      x = x + cw
    end
    -- places gained or lost since the round before: a small arrow and the number
    local mv = r.move or 0
    if mv ~= 0 then
      local cx, cy, sz = x + cols[7][1] * s / 2 - 8 * s, y + rowH / 2, 5 * s
      if mv > 0 then H.tri({ cx - sz, cy + sz * 0.6 }, { cx + sz, cy + sz * 0.6 }, { cx, cy - sz * 0.8 }, C.green)
      else H.tri({ cx - sz, cy - sz * 0.6 }, { cx + sz, cy - sz * 0.6 }, { cx, cy + sz * 0.8 }, C.red) end
      H.text(tostring(math.abs(mv)), 12 * s, cx + sz + 3 * s, y + 5 * s, mv > 0 and C.green or C.red, F.num)
    end
    y = y + rowH
  end
  H.oy = 0
  return w, h
end

return M
