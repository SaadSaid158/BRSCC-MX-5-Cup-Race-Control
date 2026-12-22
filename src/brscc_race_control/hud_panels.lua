-- hud_panels.lua: the HUD, one function per movable CSP window. Each draws from (0, 0) and
-- returns its size (or nothing when it has nothing to show). The view table comes from
-- buildView() in brscc_race_control.lua.
--
-- Modes: "practice" shows everything (for learning); "race" is what a real BRSCC driver gets:
-- the flag at the post, boards at the line, a pit board once a lap. No live timing, no overview.
-- `arrange` draws every panel with sample content so the driver can place them.
local H = require("hud_common")
local A2 = require("hud_broadcast")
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
  board = { title = "RACE 1", sub = "LAP 7 / 10",
    rows = {
      { id = 1, pos = 1, no = "83", name = "ANEMA", gap = "LEADER" },
      { id = 2, pos = 2, no = "21", name = "DAHLGREN", gap = "+1.904" },
      { id = 3, pos = 3, no = "01", name = "SAID", gap = "+0.842", me = true, pen = "+5 s" },
      { id = 4, pos = 4, no = "44", name = "KOLDERS", gap = "+0.311" },
      { id = 5, pos = 5, no = "06", name = "ROCCA", gap = "PIT", pit = true },
    } },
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
function M.flags(v, arrange)
  local f
  if v.mode == "race" then f = v.postFlag or v.lineBoard or v.finish else f = v.finish or v.flag end
  f = v.globalFlag or f or (arrange and DEMO.flag)
  if not f then return end
  local w, h = H.flagStation(v.lightPanels and LP.signal(f) or f, v.scale, v.t)
  if f == DEMO.flag then H.sample() end
  return w, h
end

-- The lower right combines lap times with the actual marshal map, including its wrap.
function M.strip(v, arrange)
  if v.mode == "race" and not arrange then return end
  local s, st = v.scale, v.strip
  local r = v.race or DEMO.race
  local w, h = 304 * s, 164 * s
  H.panel(w, h)
  H.rect(0, 0, w, 5 * s, C.stripe)
  local function lap(key, value, y)
    H.text(key, 21 * s, 18 * s, (y + 4) * s, C.mute, F.label)
    local text = value or "--:--.---"
    if H.measure(text, 26 * s, F.mono) > 198 * s then
      H.fit(text, 26 * s, 286 * s, y * s, 198 * s, C.ink, F.mono, 1)
    else
      H.roll(key, text, 26 * s, 286 * s, y * s, C.ink, F.mono, 1)
    end
  end
  lap("LAST", r.last, 17)
  H.hline(18 * s, 61 * s, 268 * s)
  lap("BEST", r.best, 69)
  local x, bw, y = 18 * s, 268 * s, 118 * s
  local function segment(k, a, b)
    if b <= a then return end
    local seg = st.segs[k]
    local width = (b - a) * bw
    local c = seg.level > 0 and C.yellow or seg.green and C.green or C.seg
    local left = x + a * bw
    H.rect(left, y, width - math.min(width * 0.12, 2 * s), 8 * s, c)
    if seg.level == 2 then
      for dx = 0, width - 2 * s, 5 * s do H.rect(left + dx, y, 2 * s, 8 * s, C.black) end
    end
  end
  for k, post in ipairs(st.posts) do
    segment(k, post.from, st.posts[k + 1] and st.posts[k + 1].from or 1)
  end
  if st.posts[1] then segment(#st.posts, 0, st.posts[1].from) end
  for _, c in ipairs(st.cars) do
    H.rect(x + c.s * bw - s, y + 10 * s, 2 * s, 6 * s, c.hazard and C.red or C.car)
  end
  H.rect(x + st.me * bw - 3 * s, y - 4 * s, 6 * s, 16 * s, C.white)
  H.fit((st.postName or ""):upper(), 15 * s, x, 139 * s, 225 * s, C.mute, F.label, 0, true)
  H.text("S/F", 15 * s, w - x, 139 * s, C.mute, F.label, 1)
  return w, h
end

-- ── race control messages ────────────────────────────────────────────────────────────────
-- Measure once per notice and scale. Find the shortest line width that keeps
-- every word within three rows, so long rulings do not get one tiny final row.
local messageLayout
local function wrapMessage(text, s, room)
  if messageLayout and messageLayout.text == text and messageLayout.scale == s then
    return messageLayout.lines, messageLayout.size
  end
  local size, lines = 24 * s, { text }
  if H.measure(text, size, F.label) > room then
    size = 20 * s
    local function wrap(width)
      local rows, line = {}, ""
      for word in text:gmatch("%S+") do
        local candidate = line == "" and word or line .. " " .. word
        if H.measure(candidate, size, F.label) > width then
          if line == "" or #rows == 2 or H.measure(word, size, F.label) > width then return end
          rows[#rows + 1], line = line, word
        else line = candidate end
      end
      rows[#rows + 1] = line
      return rows
    end
    lines = wrap(room)
    if not lines then
      local lo, hi = room, H.measure(text, size, F.label)
      lines = { text }
      for _ = 1, 8 do
        local mid = (lo + hi) / 2
        local rows = wrap(mid)
        if rows then hi, lines = mid, rows else lo = mid end
      end
      size = size * room / hi
    end
  end
  messageLayout = { text = text, scale = s, lines = lines, size = size }
  return lines, size
end

function M.messages(v, arrange)
  if v.mode == "race" and not arrange then return end
  local tk = v.ticker or (arrange and DEMO.ticker)
  if not tk then return end
  local s, base = v.scale, H.alpha
  local tag = "RACE CONTROL"
  local tagW, h, lean = 190 * s, 88 * s, 20 * s
  local span = 600 * s
  local w = span + lean
  -- Stable full-size window. UI time animates entry even while AC is paused.
  -- Replacing text in an open banner keeps the blade open.
  local age = H.since("ticker", tk.id or tk.text)
  local left = A2.messageLife - (tk.age or 0)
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
      H.alpha = base * step(0.29, 0.28, 0.235, 0.17) * (1 - dx / (10 * s))
      H.fit(tag, 23 * s, 113 * s, 29 * s, 140 * s, tk.col and C.black or C.white, F.num, 0.5)
      H.marks(8 * s, 0, h, s, rgbm(1, 1, 1, 0.16))
      local room, x = 339 * s, 221 * s
      local lines, size = wrapMessage(tk.text, s, room)
      local pitch = 25 * s
      local top = (84 * s - (#lines - 1) * pitch - size * 1.25) / 2
      for j, txt in ipairs(lines) do
        H.fit(txt, size, x, top + (j - 1) * pitch, room, j == 1 and C.ink or C.title, F.label)
      end
    end
  end
  H.alpha = base
  if tk == DEMO.ticker then H.sample() end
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
  local r = v.race or (arrange and DEMO.race)
  if not r then return end
  local s = v.scale
  local w, h = 322 * s, 184 * s
  H.panel(w, h)
  H.rect(0, 0, w, 78 * s, C.stripe)
  local position = "P" .. (r.pos or "-")
  -- Reserve the full Pxx column even while the previous position rolls away.
  H.roll("pos", position, 52 * s, 16 * s, 4 * s, C.white, F.num, 0, 88 * s)
  H.fit("/ " .. (r.total or "-"), 25 * s, 110 * s, 31 * s, 47 * s, C.white, F.num)
  H.fit(r.lapText, 25 * s, w - 16 * s, 6 * s, 144 * s, C.white, F.num, 1)
  -- clear of "/ total", which ends at 157: qualifying's "QUALIFYING · mm:ss LEFT" ran into it (seen in-game 2026-12-22)
  H.fit((r.subText or ""):upper(), 21 * s, w - 16 * s, 39 * s, 133 * s, C.white, F.label, 1)
  if r.pos then
    if posPrev and posPrev.pos ~= r.pos then
      posPrev.up, posPrev.at = r.pos < posPrev.pos, H.now
    end
    posPrev = posPrev or {}
    posPrev.pos = r.pos
    if posPrev.at and H.motion and H.now - posPrev.at < 2.5 then
      local y, d = 22 * s, posPrev.up and 6 * s or -6 * s
      H.tri({ 112 * s, y + d }, { 126 * s, y + d }, { 119 * s, y - d }, C.white)
    end
  end
  H.hline(16 * s, 131 * s, w - 32 * s)
  local function rival(y, no, name, gap, dir, key)
    H.rect(16 * s, y + 10 * s, 44 * s, 32 * s, C.plate)
    H.fit(no or "-", 20 * s, 38 * s, y + 13 * s, 39 * s, C.ink, F.mono, 0.5)
    H.fit((name or "-"):upper(), 24 * s, 73 * s, y + 10 * s, 119 * s, C.ink, F.label, 0, true)
    local identity = tostring(no or "") .. "/" .. (name or "")
    if glide[key] and glide[key].identity ~= identity then glide[key] = nil end
    local delta = gapText(gap, dir, key, v.t)
    if glide[key] then glide[key].identity = identity end
    H.fit(delta, 24 * s, w - 16 * s, y + 10 * s, 105 * s, C.ink, F.mono, 1)
  end
  rival(78 * s, r.aheadNo, r.leader and "LEADER" or r.aheadName, r.ahead, "-", "a")
  rival(131 * s, r.behindNo, r.behindName, r.behind, "+", "b")
  return w, h
end

-- The normal state is one small gauge. Expand for actual decisions and deadlines.
function M.record(v, arrange)
  if v.mode == "race" and not arrange then return end
  local rc = v.record
  if arrange and (not rc or ((rc.tl or 0) == 0 and (rc.timePen or 0) == 0 and not rc.dsq and not rc.dtLapsLeft)) then rc = DEMO.record end
  if not rc then return end
  local s, n = v.scale, rc.tl or 0
  local lines = {}
  if rc.dsq then lines[#lines + 1] = { "DISQUALIFIED", C.red } end
  if rc.dtLapsLeft and not rc.dsq then
    lines[#lines + 1] = { ("%s / %d LAP%s LEFT"):format(rc.stopGo and "STOP-GO" or "DRIVE-THROUGH", rc.dtLapsLeft, rc.dtLapsLeft == 1 and "" or "S"), C.amber }
  end
  if (rc.timePen or 0) > 0 then lines[#lines + 1] = { ("+%d S TIME PENALTY"):format(rc.timePen), C.amber } end
  if rc.tlText and (n > 0 or rc.tlText:match("^[1-9]")) then
    lines[#lines + 1] = { rc.tlText:upper(), rc.tlSevere and C.red or C.title }
  end
  local w, h = 290 * s, (55 + 26 * #lines) * s
  H.panel(w, h)
  H.blade(16 * s, 15 * s, 3 * s, 25 * s, 9 * s, C.white)
  H.blade(41 * s, 15 * s, 3 * s, 25 * s, -9 * s, C.white)
  for i = 0, 2 do H.rect(29 * s, (16 + 9 * i) * s, 2 * s, 5 * s, C.white) end
  H.text("LIMITS", 22 * s, 57 * s, 13 * s, C.white, F.label)
  for k = 1, 6 do
    local x = (137 + (k - 1) * 23) * s
    local c = k > n and C.seg or (k >= 5 and C.red or k > 1 and C.amber or C.white)
    H.rect(x, 23 * s, 19 * s, 10 * s, c)
    if k <= n then
      local flare = 1 - H.prog(H.since("limit" .. k, true), 0.45)
      if flare > 0 then H.rect(x, 36 * s, 19 * s * flare, 2 * s, c) end
    else H.forget("limit" .. k) end
  end
  if #lines > 0 then H.hline(16 * s, 50 * s, 258 * s) end
  for i, l in ipairs(lines) do H.fit(l[1], 18 * s, 16 * s, (54 + 26 * (i - 1)) * s, 258 * s, l[2], F.label) end
  return w, h
end

-- ── pit board, once a lap on the main straight (race mode) ───────────────────────────────
function M.pitBoard(v, arrange)
  local pb = v.mode == "race" and v.pitBoard
  local lines
  if pb then
    lines = {}
    for i = 1, 3 do
      local l = pb["l" .. i]
      if l then lines[#lines + 1] = l end
    end
  elseif arrange then lines = DEMO.pit end
  if not lines then return end
  local w, h = H.pitBoard(lines, v.scale)
  if lines == DEMO.pit then H.sample() end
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
  H.panel(w, h)
  H.blade(0, 0, w - s, 4 * s, s, C.stripe)
  local label = st.lights == "out" and "GO" or (st.greenLap and "GREEN FLAG LAP") or st.board
  if label then
    -- each new board is turned to face the grid (a quick flip), GO pops in
    local age = H.since("startBoard", label)
    local p = label == "GO" and H.prog(age, 0.35, H.ease.back) or H.prog(age, 0.28, H.ease.out)
    local bw = math.min(w - 10 * s, math.max(80 * s, H.measure(label, 18 * s, F.num) + 20 * s))
    local onBoard = st.board and st.lights ~= "out"           -- a board held up (OURS: drawn white, black letters)
    local bh = boardH * math.max(0.02, math.min(1.08, p))
    local by = pad + (boardH - bh) / 2
    H.blade((w - bw) / 2 - 3 * s, by, bw, bh, 6 * s, onBoard and C.white or C.strip)
    if p > 0.5 then
      local a0 = H.alpha; H.alpha = a0 * math.min(1, (p - 0.5) * 2)
      H.fit(label, 18 * s, w / 2, pad + s, bw - 6 * s, onBoard and C.black or (st.lights == "out" and C.green or C.ink), F.num, 0.5)
      H.alpha = a0
    end
  end
  local y = pad + boardH + 10 * s
  H.rect(pad - 6 * s, y - 6 * s, w - 2 * pad + 12 * s, lamp + 12 * s, C.black)
  -- the reds come up immediately together with a soft glow; lights out is instant, as it is at the track
  local on = st.lights == "red" and (0.8 + 0.2 * H.prog(H.since("startRed", true), 0.1)) or 0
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
  if st == DEMO_START then H.sample() end
  return w, h
end

-- ── results: the session's classification, and the meeting standings beside it ──────────
function M.results(v, arrange)
  local rs = v.results or (arrange and DEMO.results)
  if not rs then return end
  local nRows = math.max(#rs.rows, rs.standings and #rs.standings or 0)
  local s = v.scale
  -- Keep long classifications inside the space below the two instruction windows.
  if v.H then s = math.min(s, (v.H * 0.93 - A2.resultsOffset * s) / (94 + 22 * nRows)) end
  local pad, rowH = 14 * s, 22 * s
  local cols = { { "POS", 34 }, { "NO", 36 }, { "DRIVER", 160 }, { "LAPS", 40, 1 }, { "TIME / GAP", 92, 1 }, { "PEN", 52, 1 }, { "PTS", 40, 1 } }
  local tableW = 0
  for _, c in ipairs(cols) do tableW = tableW + c[2] * s end
  local standW = rs.standings and 190 * s or 0
  local w = pad + tableW + (rs.standings and (18 * s + standW) or 0) + pad
  local h = 40 * s + (nRows + 1) * rowH + ((rs.note or rs.standingsNote) and 32 or 16) * s
  H.panel(w, h)
  H.rect(0, 0, w, 38 * s, C.strip)
  H.blade(0, 0, 155 * s, 38 * s, 9 * s, C.stripe)
  H.marks(w - 35 * s, 0, 38 * s, s)
  H.fit(rs.title, 22 * s, pad, 5 * s, 136 * s, C.ink, F.num)
  if rs.sub then H.fit(rs.sub, 16 * s, pad + tableW - 26 * s, 9 * s, tableW - 185 * s, C.title, F.label, 1) end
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
    if k % 2 == 1 then H.rect(pad, y, tableW, rowH, C.row) end
    if r.me then H.rect(0, y, pad + tableW, rowH, C.plate); H.rect(0, y, 5 * s, rowH, C.stripe) end
    local vals = { r.pos, r.no or "", r.name, tostring(r.laps), r.time, r.pen, r.pts }
    x = pad
    for i, c in ipairs(cols) do
      local col = r.muted and C.mute or C.ink
      if i == 1 and r.dsq then col = C.red end
      if i == 6 and r.pen ~= "" then col = r.dsq and C.red or C.amber end
      local font = i == 3 and F.label or F.mono
      local cw = c[2] * s
      if i == 2 and r.no then
        H.rect(x + 2 * s, y + 2 * s, cw - 5 * s, rowH - 4 * s, C.plate)
        H.fit(r.no, 14 * s, x + cw / 2, y + 2 * s, cw - 6 * s, C.ink, F.mono, 0.5)
      else
        H.fit(vals[i], i == 3 and 16 * s or 14 * s, c[3] and x + cw - 4 * s or x + 4 * s, y + 2 * s, cw - 8 * s, col, font, c[3] and 1 or 0, i == 3)
      end
      x = x + cw
    end
    y = y + rowH
  end
  H.alpha = a0
  if rs.note then H.fit(rs.note, 14 * s, pad, y + 6 * s, tableW, C.mute, F.label) end
  if rs.standings then
    local sx = pad + tableW + 18 * s
    H.rect(sx - 9 * s, 10 * s, 1, h - 20 * s, C.rule)
    H.text("MEETING", 22 * s, sx, 6 * s, C.ink, F.num)
    local sy = 40 * s + rowH
    H.text("PTS", 11 * s, sx + standW - 6 * s, 40 * s + 5 * s, C.mute, F.label, 1)
    for k, st in ipairs(rs.standings) do
      if k % 2 == 1 then H.rect(sx, sy, standW, rowH, C.row) end
      H.text(tostring(k), 15 * s, sx + 6 * s, sy + 2 * s, C.ink, F.num)
      H.fit(st[1], 16 * s, sx + 28 * s, sy + 2 * s, 110 * s, C.ink, F.label, 0, true)
      H.text(tostring(st[2]), 15 * s, sx + standW - 6 * s, sy + 2 * s, C.ink, F.num, 1)
      sy = sy + rowH
    end
    if rs.standingsNote then H.fit(rs.standingsNote, 13 * s, sx, h - 24 * s, standW, C.mute, F.label) end
  end
  if rs == DEMO.results then H.sample() end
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
  local w = math.max(width or 0, 420 * s)
  if w < 560 * s then
    local ratio = (w - 2 * pad - 137 * s) / fixed
    for k, c in ipairs(cols) do if k ~= 2 then c[1] = c[1] * ratio end end
    fixed = fixed * ratio
  end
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
    H.fit(heads[k], 14 * s, ax, 4 * s, cw - 9 * s, C.title, F.label, c[2])
    x = x + cw
  end
  local y = 28 * s
  for i, r in ipairs(rows) do
    if i % 2 == 1 then H.rect(0, y, w, rowH, C.row) end
    if r.me then H.rect(0, y, w, rowH, C.plate); H.rect(0, y, 5 * s, rowH, C.stripe) end
    x = pad
    local vals = { tostring(r.pos), r.name, tostring(r.points), tostring(r.net), tostring(r.pp or ""), tostring(r.wins or "") }
    for k = 1, 6 do
      local cw, al = cols[k][1] * s, cols[k][2]
      local ax = al == 1 and (x + cw - 6 * s) or (x + 6 * s)
      local font = k == 2 and F.label or F.mono
      local tags = k == 2 and r.tags and r.tags ~= "" and r.tags or nil
      local tagW = tags and math.min(0.45 * cw, H.measure(tags, 11 * s, F.label) + 8 * s) or 0
      H.fit(vals[k], k == 2 and 16 * s or 14 * s, ax, y + 3 * s, cw - tagW - 10 * s, r.me and C.white or C.title, font, al, k == 2)
      if tags then H.fit(tags, 11 * s, x + cw - 4 * s, y + 6 * s, tagW - 5 * s, C.mute, F.label, 1) end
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

-- ── the Leaderboard: the whole running order, A2 style; a car that gains or loses places slides to its new row ──
-- v.board = { title, sub, rows = { { id, pos, no, name, gap, pen, me, pit } } }. Practice view only: a BRSCC driver
-- gets no live running order in a race (the pit board does that job), so Race mode hides it like the timing.
local slots, boardKey = {}, nil
local function slide(id, k, now)
  local sl = slots[id]
  if not sl then sl = { from = k, to = k, at = -1e9 }; slots[id] = sl end
  if sl.to ~= k then
    local cur = sl.from + (sl.to - sl.from) * H.prog(now - sl.at, 0.45, H.ease.inout)
    sl.from, sl.to, sl.at, sl.gained = cur, k, now, k < sl.to
  end
  if not H.motion then return k, sl end
  return sl.from + (sl.to - sl.from) * H.prog(now - sl.at, 0.45, H.ease.inout), sl
end

function M.leaderboard(v, arrange)
  if v.mode == "race" and not arrange then return end
  local b = v.board or (arrange and DEMO.board)
  if not b or #b.rows == 0 then return end
  local key = (b.title or "") .. "#" .. #b.rows
  if key ~= boardKey then slots, boardKey = {}, key end   -- a new session or field: no slides from the old one
  local s = v.scale
  -- a big field shrinks to fit between the start lights and Timing, never under them
  if v.H then s = math.min(s, (v.H * 0.93 - A2.leaderboardReserve * s) / (74 + 26 * #b.rows)) end
  local pad, rowH, headH = 12 * s, 26 * s, 40 * s
  local cols = { { 32, 1 }, { 40, 0.5 }, { 0, 0 }, { 74, 1 }, { 52, 1 } }   -- pos, no, name (flex), gap, pen
  local w = 320 * s   -- OURS: clears the centred Results table on a 1280-wide screen
  local nameW = w - 2 * pad
  for i, c in ipairs(cols) do if i ~= 3 then nameW = nameW - c[1] * s end end
  cols[3][1] = nameW / s
  local h = headH + 18 * s + #b.rows * rowH + pad
  H.panel(w, h)
  H.rect(0, 0, w, headH, C.strip)
  H.blade(0, 0, 150 * s, headH, 9 * s, C.stripe)
  H.marks(w - 35 * s, 0, headH, s)
  H.fit(b.title or "LEADERBOARD", 22 * s, pad, 6 * s, 128 * s, C.ink, F.num)
  if b.sub then H.fit(b.sub, 16 * s, w - 44 * s, 10 * s, w - 210 * s, C.title, F.label, 1) end
  local y0 = headH + 18 * s
  local x = pad
  for i, head in ipairs({ "POS", "NO", "DRIVER", "GAP", "PEN" }) do
    local cw, al = cols[i][1] * s, cols[i][2]
    H.text(head, 11 * s, al == 1 and x + cw - 4 * s or (al == 0.5 and x + cw / 2 or x + 6 * s), headH + 3 * s, C.mute, F.label, al)
    x = x + cw
  end
  -- moving rows drawn last, so a car overtaking slides over the row it passes
  local now, order = H.now or 0, {}
  for k, r in ipairs(b.rows) do
    local at, sl = slide(r.id or r.no or k, k, now)
    order[#order + 1] = { r = r, at = at, sl = sl, moving = math.abs(at - k) > 0.01 }
  end
  table.sort(order, function(p, q) if p.moving ~= q.moving then return q.moving end return p.at < q.at end)
  for _, o in ipairs(order) do
    local r, y = o.r, y0 + (o.at - 1) * rowH
    local stripe = math.floor(o.at + 0.5) % 2 == 1
    if r.me then H.rect(0, y, w, rowH, C.plate); H.rect(0, y, 5 * s, rowH, C.stripe)
    elseif o.moving then H.rect(pad, y, w - 2 * pad, rowH, C.strip)
    elseif stripe then H.rect(pad, y, w - 2 * pad, rowH, C.row) end
    local col = r.pit and C.mute or C.ink
    x = pad
    -- Keep the first 13 px clear for the change arrow, including two-digit positions.
    H.fit(tostring(r.pos or ""), 16 * s, x + cols[1][1] * s - 4 * s, y + 3 * s, cols[1][1] * s - 17 * s, col, F.num, 1)
    -- places gained or lost in the last 2.5 s: a green or red arrow beside the position
    local sl = o.sl
    if H.motion and sl and sl.at > -1e8 and now - sl.at < 2.5 then
      local ax, ay, d = x + 3 * s, y + rowH / 2, 4 * s
      if sl.gained then H.tri({ ax, ay + d }, { ax + 2 * d, ay + d }, { ax + d, ay - d }, C.green)
      else H.tri({ ax, ay - d }, { ax + 2 * d, ay - d }, { ax + d, ay + d }, C.red) end
    end
    x = x + cols[1][1] * s
    local cw = cols[2][1] * s
    H.rect(x + 3 * s, y + 3 * s, cw - 6 * s, rowH - 6 * s, C.plate)
    H.fit(r.no or "-", 14 * s, x + cw / 2, y + 4 * s, cw - 8 * s, C.ink, F.mono, 0.5)
    x = x + cw
    H.fit((r.name or ""):upper(), 17 * s, x + 8 * s, y + 3 * s, cols[3][1] * s - 12 * s, col, F.label, 0, true)
    x = x + cols[3][1] * s
    cw = cols[4][1] * s
    local gap = (r.gap and r.gap ~= "") and r.gap or "-"      -- interval not measured yet (no lap together)
    H.fit(gap, 15 * s, x + cw - 4 * s, y + 4 * s, cw - 6 * s, r.pit and C.amber or col, F.mono, 1)
    x = x + cw
    cw = cols[5][1] * s
    if r.pen and r.pen ~= "" then H.fit(r.pen, 14 * s, x + cw - 4 * s, y + 4 * s, cw - 6 * s, C.amber, F.mono, 1) end
  end
  if b == DEMO.board then H.sample() end
  return w, h
end

function M.resetMotion()
  glide, posPrev, slots, boardKey, messageLayout = {}, nil, {}, nil, nil
end
return M
