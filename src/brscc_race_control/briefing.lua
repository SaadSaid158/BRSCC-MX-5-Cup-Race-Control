-- briefing.lua: the meeting's Final Instructions, as the driver gets them at a real BRSCC round. Pure logic, no CSP API.
-- Everything quoted comes from the 2026 regulations (REGS), the Motorsport UK NCR or the meeting's own settings;
-- nothing here is a rule of its own.
local R = require("rules")

local M = {}

-- m: the meeting (meeting.lua). opts: { trackName, pitboxes, neutralisation = "sc" | "code60" | "fcy", lightPanels }
-- -> { title, sub, sections = { { heading, lines = { ... } } } }
function M.build(m, opts)
  opts = opts or {}
  local ev = m.seasonEvent and R.calendar[m.seasonEvent]
  local title = ev and ("Round " .. m.seasonEvent .. ": " .. ev.name) or ("BRSCC meeting: " .. (opts.trackName or m.track))
  local sub = ev and (ev.date .. " · " .. (opts.trackName or ev.name)) or "One-off meeting (not championship)"
  local sections = {}
  local function add(heading, lines) sections[#sections + 1] = { heading = heading, lines = lines } end

  -- timetable
  local tt = {}
  for _, s in ipairs(m.sessions) do
    if s.type == 2 then
      tt[#tt + 1] = ("%s: %d minutes. At least 3 laps to qualify (REGS 2.3.2)."):format(s.name, m.opts.qualiMinutes)
    else
      local len = m.opts.raceMinutes and (m.opts.raceMinutes .. " minutes") or (m.opts.raceLaps .. " laps")
      local grid = s.key == "race1" and "grid from qualifying" or ("grid from " .. (s.key == "race2" and "Race 1" or "Race 2") .. "'s result")
      tt[#tt + 1] = ("%s: %s, %s (REGS 2.3.3)."):format(s.name, len, grid)
    end
  end
  if m.opts.raceMinutes then
    tt[#tt + 1] = "Timed races end when the leader crosses the line after the time is up."
  end
  add("Timetable", tt)

  -- the start
  add("The start", {
    "Standing start (REGS 2.5): 1 minute, 30 second and 5 second boards, then the red lights; lights out starts the race.",
    "Moving before lights out is a false start (NCR App.6 Art.7).",
  })

  -- on track
  local n = opts.neutralisation or "sc"
  local neut = n == "code60" and "Code 60 (NCR App.8 Art.3): 60 km/h, no overtaking, until the green."
    or (n == "fcy" and "Full Course Yellow (NCR App.8 Art.4): 80 km/h, no overtaking, until the green."
    or "Safety Car (REGS 2.12, NCR App.8 Art.2): no overtaking; close up behind it; overtaking again only after the line at the restart.")
  add("On track", {
    "Yellow: slow down, no overtaking until past the incident. Double yellow: be ready to stop (NCR App.8 1.7).",
    opts.lightPanels and ("Light panels in use (NCR App.8 1.1): panel signals take priority; the Safety Car and red " ..
      "are shown on every panel at once by Race Control (1.6, 2.4); marshals' yellow flags mark the incident (1.6).")
      or "Flags only at this circuit: the Safety Car boards are shown post by post (NCR App.8 2.4).",
    neut,
    ("Track limits (NCR App.7 1.11): a warning, then the black and white flag, then time penalties. Corners the whole field " ..
      "takes as the racing line are treated as track. Forced off by contact or avoiding an incident is a justifiable " ..
      "reason (1.6) and isn't counted; a spin of your own is. One incident counts once."),
    "Red flag (REGS 2.6): slow down, no overtaking, return to the grid. The race may be restarted, resumed or declared.",
  })

  -- pit lane
  add("Pit lane", {
    ("Speed limit %d km/h (REGS 2.7.4)."):format(R.pitLimitKmh),
    ("A drive-through must be served within %d laps of being shown (NCR Ch.12 App.10 2.1)."):format(R.serveWithinLaps),
  })

  -- stewards
  add("Stewards", {
    "Contact is judged by who could have avoided it; sanctions per REGS 4.2.2. Every decision is in the race report.",
    ("Penalty points carry over the season; %d in 12 months is a referral (NCR Ch.2 App.12)."):format(R.penaltyPointReferral),
    "The same rules apply to every driver.",
  })

  -- the field
  local field = { ("%d drivers."):format(#m.entries) }
  if opts.pitboxes then field[#field + 1] = ("%d pit boxes at this circuit."):format(opts.pitboxes) end
  add("The field", field)

  return { title = title, sub = sub, sections = sections }
end

-- -> self-contained HTML, in the championship page's style
function M.html(b)
  local function esc(s) return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
  local out = { '<!doctype html><html lang="en-GB"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">',
    "<title>Final Instructions</title><style>",
    ":root{--bg:#141925;--panel:#1c2438;--strip:#171c2b;--ink:#fff;--mute:#aeb4c2;--rule:#cc1229}",
    "body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.55 'Segoe UI',system-ui,sans-serif}",
    "main{max-width:820px;margin:0 auto;padding:24px 16px 48px}h1{font-size:24px;margin:0 0 4px;font-weight:600}",
    ".sub{color:var(--mute);margin:0 0 22px}section{background:var(--panel);margin:0 0 16px}",
    "h2{margin:0;background:var(--strip);font-size:13px;letter-spacing:.06em;text-transform:uppercase;color:#d1d6e0;",
    "text-align:center;padding:5px;border-bottom:2px solid var(--rule)}ul{margin:0;padding:12px 16px 12px 34px}li{margin:4px 0}",
    "</style></head><body><main>",
    "<p class=sub>BRSCC Mazda MX-5 Championship · Final Instructions</p>",
    "<h1>" .. esc(b.title) .. "</h1><p class=sub>" .. esc(b.sub) .. "</p>" }
  for _, s in ipairs(b.sections) do
    out[#out + 1] = "<section><h2>" .. esc(s.heading) .. "</h2><ul>"
    for _, l in ipairs(s.lines) do out[#out + 1] = "<li>" .. esc(l) .. "</li>" end
    out[#out + 1] = "</ul></section>"
  end
  out[#out + 1] = "</main></body></html>"
  return table.concat(out, "\n")
end

return M
