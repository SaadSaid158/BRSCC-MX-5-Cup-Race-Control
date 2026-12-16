-- cooldown.lua: after the chequered flag (REGS 2.8). Pure logic.
-- Drivers must slow progressively, stay behind any competitor ahead of them, and return to the pit lane.
-- This tracks the order cars took the flag in and reports anyone who passes a finished car ahead.
local M = {}

function M.new() return { order = {}, at = {}, reported = {} } end

-- A car took the chequered flag: it joins the cool-down queue in that order.
function M.finished(st, id)
  if st.at[id] then return end
  st.order[#st.order + 1] = id
  st.at[id] = #st.order
end

-- progress: id -> absolute track progress (laps completed + lap fraction). Leave out (nil) a car that
-- has entered the pit lane: passing a car going into the pits is not an offence.
-- Returns { {passer=, passed=} } for new passes of a car that finished ahead (REGS 2.8 II), each once.
function M.check(st, progress, lengthM)
  -- A lapped finisher can be ahead on the road. Require a physical change of order.
  if lengthM then
    local out = {}
    local previous = st.prev or {}
    st.prev = progress
    local function gap(a, b) return ((a - b + 0.5) % 1 - 0.5) * lengthM end
    local window = require("rules").yellow.passWindowM
    for i, a in pairs(progress) do
      for j, b in pairs(progress) do
        if i ~= j and previous[i] and previous[j] then
          local before, after = gap(previous[i], previous[j]), gap(a, b)
          if before < 0 and before > -window and after >= 0 and after < window then
            local key = tostring(i) .. ">" .. tostring(j)
            if not st.reported[key] then
              st.reported[key] = true
              out[#out + 1] = { passer = i, passed = j }
            end
          end
        end
      end
    end
    return out
  end
  local out = {}
  for i = 1, #st.order do
    for j = i + 1, #st.order do
      local ahead, behind = st.order[i], st.order[j]
      local pa, pb = progress[ahead], progress[behind]
      local key = tostring(behind) .. ">" .. tostring(ahead)
      if pa and pb and pb > pa and not st.reported[key] then
        st.reported[key] = true
        out[#out + 1] = { passer = behind, passed = ahead }
      end
    end
  end
  return out
end

return M
