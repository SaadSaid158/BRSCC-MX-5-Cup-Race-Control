-- champpage.lua: the championship page, one self-contained HTML file rewritten after every event
-- (Documents/Assetto Corsa/brscc-race-control/championship.html). Pure logic, no CSP API: the same season
-- functions as the in-game Championship window, so the two never disagree.
local R = require("rules")
local SN = require("season")

local M = {}

local function esc(s)
  return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local CSS = [[
:root{--bg:#141925;--panel:#1c2438;--strip:#171c2b;--ink:#fff;--mute:#aeb4c2;--rule:#cc1229;--row:rgba(255,255,255,.04);--me:#8cc8ff;--amber:#ff9e1a;--red:#f2554b}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.5 "Segoe UI",system-ui,sans-serif}
main{max-width:1060px;margin:0 auto;padding:24px 16px 48px}
h1{font-size:26px;margin:0 0 4px;font-weight:600}.sub{color:var(--mute);margin:0 0 24px}
section{background:var(--panel);margin:0 0 20px}h2{margin:0;background:var(--strip);font-size:13px;letter-spacing:.06em;
text-transform:uppercase;color:#d1d6e0;text-align:center;padding:5px;border-bottom:2px solid var(--rule)}
.in{padding:12px 16px;overflow-x:auto}table{border-collapse:collapse;width:100%}th{color:var(--mute);font-weight:400;font-size:12px;
text-align:left;padding:4px 8px}td{padding:6px 8px;font-variant-numeric:tabular-nums}tbody tr:nth-child(odd){background:var(--row)}
td.n,th.n{text-align:right}tr.me td{color:var(--me)}.tag{font-size:11px;color:var(--mute);margin-left:6px}
.done{color:var(--mute)}.next{color:var(--amber)}.red{color:var(--red)}.amber{color:var(--amber)}
.note{color:var(--mute);font-size:13px;margin:8px 0 0}
]]

-- season -> HTML text. generated: a date/time string for the footer.
function M.html(season, generated)
  local out = {}
  local function w(s) out[#out + 1] = s end
  local held = SN.held(season)
  local final = SN.finished(season)
  local ev = SN.currentEvent(season)
  local me
  for _, e in ipairs(season.entries) do if e.isPlayer then me = e.name end end
  w('<!doctype html><html lang="en-GB"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">')
  w("<title>" .. esc(R.championship.name) .. "</title><style>" .. CSS .. "</style></head><body><main>")
  w("<h1>" .. esc(R.championship.name) .. "</h1>")
  w(('<p class="sub">%s · %d of 20 rounds%s</p>'):format(final and "Final standings" or "Standings", #held,
    ev and (" · next: " .. esc(ev.name) .. ", " .. esc(ev.date)) or ""))

  -- standings
  w("<section><h2>Standings</h2><div class=in><table><thead><tr><th class=n>Pos</th><th>Driver</th>")
  w(("<th class=n>%s</th><th class=n>%s</th><th class=n>Pen. pts</th><th class=n>Wins</th><th class=n>Podiums</th></tr></thead><tbody>")
    :format(final and "Points" or "Points", final and "Gross" or "Net"))
  for k, r in ipairs(SN.standings(season)) do
    local rec = SN.record(season, r.name)
    local tags = (r.masters and '<span class=tag>Masters</span>' or "") .. (r.rookie and '<span class=tag>Rookie</span>' or "")
    local netShown = #held > R.points.dropLowest
    w(('<tr%s><td class=n>%d</td><td>%s%s</td><td class=n>%d</td><td class=n>%s</td><td class=n>%s</td><td class=n>%d</td><td class=n>%d</td></tr>')
      :format(r.name == me and ' class=me' or "", k, esc(r.name), tags, final and r.total or r.gross,
        final and r.gross or (netShown and r.total or "-"), r.penaltyPoints > 0 and r.penaltyPoints or "",
        rec.wins, rec.podiums))
  end
  w("</tbody></table>")
  w('<p class=note>' .. (final and "Best rounds less the 3 lowest (REGS 1.6.2), less penalty points x3 (REGS 4.2.4)."
    or "During the season: points less penalty points x3 (REGS 4.2.4). Net: with the 3 lowest rounds dropped " ..
    "(REGS 1.6.2), the final score; shown once more than 3 rounds are held. Ties: NCR Ch.4 App.3 Art.4.") .. "</p></div></section>")

  -- calendar and winners
  w("<section><h2>Calendar</h2><div class=in><table><thead><tr><th>Round</th><th>Event</th><th>Date</th><th>Winners</th></tr></thead><tbody>")
  for i, e in ipairs(R.calendar) do
    local first = SN.firstRound(i)
    local winners = {}
    for r = first, first + e.races - 1 do
      local rd = season.rounds[r]
      if rd then
        local win = "-"
        for name, p in pairs(rd.pos or {}) do if p == 1 then win = name end end
        winners[#winners + 1] = ("R%d %s"):format(r, esc(win))
      end
    end
    local cls = (i < season.event) and "done" or ((i == season.event and not final) and "next" or "")
    w(("<tr class='%s'><td>%d-%d</td><td>%s%s</td><td>%s</td><td>%s</td></tr>"):format(cls, first, first + e.races - 1,
      esc(e.name), e.final and '<span class=tag>Final</span>' or "", esc(e.date),
      #winners > 0 and table.concat(winners, " · ") or (cls == "next" and "Next" or "")))
  end
  w("</tbody></table></div></section>")

  -- trophies
  for _, t in ipairs({ { "masters", "Masters Trophy (REGS 1.4.1 / 1.7.3)" }, { "rookie", "Rookie Trophy (REGS 1.4.1 / 1.7.3)" } }) do
    local rows = SN.trophy(season, t[1])
    w("<section><h2>" .. t[2] .. "</h2><div class=in>")
    if #rows == 0 then w("<p class=note>No eligible drivers in this field.</p>")
    else
      w("<table><thead><tr><th class=n>Pos</th><th>Driver</th><th class=n>Points</th></tr></thead><tbody>")
      for k, r in ipairs(rows) do
        if k > 5 then break end
        w(("<tr%s><td class=n>%d</td><td>%s</td><td class=n>%d</td></tr>"):format(r.name == me and ' class=me' or "", k,
          esc(r.name), final and r.total or r.gross))
      end
      w("</tbody></table>")
    end
    w("</div></section>")
  end

  -- discipline: penalty points and Driving Standards warnings
  w("<section><h2>Penalty points and driving standards</h2><div class=in>")
  local any = false
  for _, r in ipairs(SN.standings(season)) do
    if r.penaltyPoints > 0 then
      any = true
      w(("<p>%s: %d penalty point%s of %d%s</p>"):format(esc(r.name), r.penaltyPoints, r.penaltyPoints == 1 and "" or "s",
        R.penaltyPointReferral, r.penaltyPoints >= R.penaltyPointReferral and ' <span class=red>referred (NCR Ch.2 App.12)</span>' or ""))
    end
  end
  for _, wr in ipairs(season.dsp and season.dsp.log or {}) do
    any = true
    local evName = R.calendar[wr.event] and R.calendar[wr.event].name or ("event " .. wr.event)
    w(("<p class='%s'>%s Warning, %s: %s, %s</p>"):format(wr.warning == "red" and "red" or "amber",
      wr.warning == "red" and "Red" or "Yellow", esc(evName), esc(wr.name), esc(wr.reason)))
  end
  local ex = SN.excluded(season)
  if #ex > 0 then any = true; w("<p class=red>Not eligible for the next event: " .. esc(table.concat(ex, ", ")) .. "</p>") end
  if not any then w("<p class=note>None this season.</p>") end
  w("</div></section>")

  w(('<p class=note>Written by BRSCC Race Control%s. Content Manager\'s own championship points are left at zero: these standings are the official ones.</p>')
    :format(generated and (", " .. esc(generated)) or ""))
  w("</main></body></html>")
  return table.concat(out, "\n")
end

return M
