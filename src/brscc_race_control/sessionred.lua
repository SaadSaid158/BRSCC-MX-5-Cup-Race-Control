-- sessionred.lua: a red flag in practice or qualifying (REGS 2.6.1, 2.3.1). Pure logic, no CSP API.
-- Red: every car slows and returns to the pit lane (REGS 2.6.1: "to the pit lane, during practice").
-- The Clerk "shall not be obliged to resume" (REGS 2.3.1): we resume once the circuit has been clear a while
-- and enough of the session is left, otherwise the session stays stopped (all OURS timings, R.redFlag).
-- A lap that a red flag fell in doesn't count (OURS: nobody can set a time slowing to the pits).
local R = require("rules")
local M = {}

function M.new() return { phase = "none", t = 0, clearT = 0, inLap = {} } end

-- ev: { stoppedS = longest any car has been stopped ON the track, hazards = any hazard on track,
--   clerkRed = bool, timeLeftS = session time left, allIn = every running car is back in the pit lane }
-- The session restarts only once the field is back in the pit lane (REGS 2.6.1), or after sessionMaxRedS
-- (OURS; in-game the first try resumed after 80 s with most cars still crawling round at 60 km/h)
-- -> "red" | "resume" | "ended" | nil
function M.update(st, dt, ev)
  local F = R.redFlag
  if st.phase == "none" then
    if ev.clerkRed or (ev.stoppedS or 0) >= F.sessionAutoAfterS then
      st.phase, st.t, st.clearT = "red", 0, 0
      return "red"
    end
  elseif st.phase == "red" then
    st.t = st.t + dt
    st.clearT = ev.hazards and 0 or st.clearT + dt
    if st.t >= F.sessionMinRedS and st.clearT >= F.sessionClearS and (ev.allIn or st.t >= F.sessionMaxRedS) then
      if (ev.timeLeftS or 0) < F.sessionMinLeftS then st.phase = "ended"; return "ended" end
      st.phase = "none"
      return "resume"
    end
  end
  return nil
end

function M.isRed(st) return st ~= nil and (st.phase == "red" or st.phase == "ended") end

-- Every car on the track when the red is shown: its current lap won't count.
function M.markLaps(st, ids) for _, id in ipairs(ids) do st.inLap[id] = true end end

-- A lap was completed: does it count? (and clears the mark for the next lap)
function M.lapCounts(st, id)
  if M.isRed(st) then st.inLap[id] = nil; return false end
  local hit = st.inLap[id]
  st.inLap[id] = nil
  return not hit
end

return M
