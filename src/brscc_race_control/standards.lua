-- standards.lua: the BRSCC Driving Standards Policy 2026 (dated 01 January 2026). Pure logic, no CSP API.
--
-- The policy: after investigating, the Organisers issue No Further Action, a Yellow Warning (driving
-- standards fell below the expected level) or a Red Warning (significantly below, or a second Yellow
-- Warning in the season). A Red Warning goes to a three-person review panel; its outcome "includes,
-- but not be limited to; no further action, suspension of club membership and/or permanent expulsion".
-- Without racing membership the club can't accept an entry, so the driver can't race.
--
-- What the policy leaves to the Organisers' opinion is ours (R.dsp, marked OURS): which meeting records
-- fall below the level, and the panel's outcome. The same for every driver, the player included.
local R = require("rules")

local M = {}

function M.new() return { yellow = {}, red = {}, suspended = {}, log = {} } end

-- The Organisers' review of one driver's meeting.
-- rec: { contactPenalties = n, contactDsq = bool } -> "nfa" | "yellow" | "red", reason
function M.review(rec)
  if rec.contactDsq then return "red", "disqualified for contact: standards significantly below the expected level" end
  local n = rec.contactPenalties or 0
  if n >= R.dsp.yellowAfterContactPenalties then
    return "yellow", ("%d contact penalties in the meeting: standards below the expected level"):format(n)
  end
  return "nfa"
end

-- Apply the review to the season record (st from M.new). Two Yellow Warnings in a season = a Red
-- Warning; a Red Warning = the panel's outcome, suspended for the next R.dsp.redSuspendEvents meetings.
-- Returns "nfa" | "yellow" | "red".
function M.issue(st, name, rec, event)
  local out, reason = M.review(rec)
  if out == "nfa" then return out end
  if out == "yellow" then
    st.yellow[name] = (st.yellow[name] or 0) + 1
    st.log[#st.log + 1] = { name = name, event = event, warning = "yellow", reason = reason }
    if st.yellow[name] < 2 then return "yellow" end
    out, reason = "red", "second Yellow Warning of the season"
  end
  st.red[name] = (st.red[name] or 0) + 1
  st.suspended[name] = event + R.dsp.redSuspendEvents
  st.log[#st.log + 1] = { name = name, event = event, warning = "red", reason = reason }
  return "red"
end

-- Suspended (no racing membership, so no entry) for this event?
function M.suspendedFor(st, name, event)
  local untilEv = st.suspended[name]
  return untilEv ~= nil and event > (untilEv - R.dsp.redSuspendEvents) and event <= untilEv
end

return M
