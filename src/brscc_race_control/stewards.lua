-- stewards.lua: penalty decisions and the per-driver ledger. Pure logic, no CSP API.
-- The caller (main.lua) detects events and acts on the decisions this returns:
-- showing flags, sending the AI to the pits, writing results.
local R = require("rules")

local M = {}

function M.newDriver(id)
  return {
    id = id,
    trackLimits = 0,        -- breaches this race (R.trackLimitsLadder index)
    timePenaltyS = 0,       -- added to elapsed time at the end
    gridDrop = 0,           -- carried to the next race (REGS 4.2.2 / NCR Annexe A 1.7)
    pending = {},           -- unserved drive-through / stop-go: { kind=, notifiedLap= }
    deletedLaps = {},       -- qualifying: lap number -> true
    penaltyPoints = 0,      -- this event; the caller adds it to the season ledger
    dsq = false,
    log = {},               -- evidence trail (REGS 2.13 equivalent)
  }
end

local function record(d, entry)
  d.log[#d.log + 1] = entry
  return entry
end

-- ctx: { session = "practice"|"qualifying"|"race", lap = n, lapsTotal = n|nil,
--        minutesLeft = n|nil, time = t }
local function isLate(ctx)
  local lap = ctx.leaderLap or ctx.lap   -- "last five laps" of the race = the leader's
  if ctx.lapsTotal and ctx.lapsTotal > 0 and (ctx.lapsTotal - lap) < R.lateConversion.lastLaps then return true end
  if ctx.minutesLeft and ctx.minutesLeft < R.lateConversion.lastMinutes then return true end
  return false
end

-- Apply one penalty. kind: "reprimand" | "time" | "drive_through" | "stop_go" | "grid" | "dsq_session"
-- Returns the decision record.
function M.penalise(d, kind, ctx, opts)
  opts = opts or {}
  local dec = { kind = kind, reason = opts.reason, lap = ctx.lap, time = ctx.time, ref = opts.ref }

  if (kind == "drive_through" or kind == "stop_go") and (ctx.session ~= "race" or isLate(ctx)) then
    -- NCR Ch.12 App.10 Art.2.1(l): late or unservable -> time penalty; still 0 penalty points (App.12 1.4)
    dec.convertedFrom = kind
    kind, dec.kind = "time", "time"
    dec.seconds = R.lateConversion.timeS
    dec.pointsKind = dec.convertedFrom
  end

  if kind == "time" then
    dec.seconds = math.min(dec.seconds or opts.seconds or 0, R.maxTimePenaltyS)
    d.timePenaltyS = d.timePenaltyS + dec.seconds
  elseif kind == "drive_through" or kind == "stop_go" then
    d.pending[#d.pending + 1] = { kind = kind, notifiedLap = ctx.lap, seconds = opts.seconds }
  elseif kind == "grid" then
    dec.places = math.min(opts.places or 0, R.maxPlacePenalty)
    d.gridDrop = d.gridDrop + dec.places
  elseif kind == "dsq_session" then
    d.dsq = true
  end

  local pk = dec.pointsKind or kind
  local pts = opts.penaltyPoints
  if pts == nil then pts = R.penaltyPoints[pk] or 0 end
  dec.penaltyPoints = pts
  d.penaltyPoints = d.penaltyPoints + pts
  return record(d, dec)
end

-- Red flag Case B roll-back (NCR Ch.12 App.6 Art.9.1f): track-limits breaches on the laps the roll-back
-- removes don't count. fromLap = the car's completed laps at its classified crossing; a breach recorded with
-- ctx.lap >= fromLap happened on a removed lap. Its count, time penalty, unserved drive-through and penalty
-- points are taken back; the log keeps it, marked void. Returns how many breaches were removed.
function M.rollBackTrackLimits(d, fromLap)
  local removed = 0
  for _, e in ipairs(d.log) do
    if not e.void and e.lap and e.lap >= fromLap and type(e.reason) == "string" and e.reason:find("^track limits #") then
      e.void = "NCR Ch.12 App.6 Art.9.1f"
      removed = removed + 1
      d.trackLimits = math.max(0, d.trackLimits - 1)
      if e.kind == "time" then d.timePenaltyS = math.max(0, d.timePenaltyS - (e.seconds or 0))
      elseif e.kind == "drive_through" then
        for k = #d.pending, 1, -1 do
          if d.pending[k].kind == "drive_through" and d.pending[k].notifiedLap == e.lap then table.remove(d.pending, k); break end
        end
      elseif e.kind == "dsq_session" then d.dsq = false end
      d.penaltyPoints = math.max(0, d.penaltyPoints - (e.penaltyPoints or 0))
    end
  end
  if removed > 0 then d.tlHoldUntilLap = nil end
  return removed
end

-- Track-limits breach (NCR Ch.12 App.7 Art.1.6 / 1.11).
-- Returns { action=, flag=, decision= } for the caller to act on.
function M.trackLimits(d, ctx)
  if ctx.session == "qualifying" then
    d.deletedLaps[ctx.lap] = true                    -- App.7 1.11(a)
    return { action = "delete_lap", decision = record(d, { kind = "lap_deleted", lap = ctx.lap, time = ctx.time, reason = "track limits" }) }
  elseif ctx.session == "practice" then
    return { action = "none", decision = record(d, { kind = "noted", lap = ctx.lap, time = ctx.time, reason = "track limits" }) }
  end

  -- App.7 1.11: "signals must have been displayed to the driver before moving up the scale".
  -- Signals/boards are shown at the control line, so after a step is issued the car must cross
  -- the line before a further breach can move it up. Breaches in between are logged only.
  if d.tlHoldUntilLap and ctx.lap < d.tlHoldUntilLap then
    d.tlHeld = (d.tlHeld or 0) + 1
    return { action = "held", count = d.trackLimits, decision = record(d, { kind = "noted", lap = ctx.lap,
      time = ctx.time, reason = "track limits (previous signal not yet shown)", ref = "NCR Ch.12 App.7 Art.1.11" }) }
  end

  d.trackLimits = d.trackLimits + 1
  local step = R.trackLimitsLadder[math.min(d.trackLimits, #R.trackLimitsLadder)]
  if step.action ~= "none" then d.tlHoldUntilLap = ctx.lap + 1 end
  local out = { action = step.action, flag = step.flag, count = d.trackLimits }
  local why = { reason = "track limits #" .. d.trackLimits, ref = "NCR Ch.12 App.7 Art.1.11" }

  if step.action == "time" then
    why.seconds = step.seconds
    out.decision = M.penalise(d, "time", ctx, why)
  elseif step.action == "drive_through" then
    out.decision = M.penalise(d, "drive_through", ctx, why)
  elseif step.action == "black" then
    out.decision = M.penalise(d, "dsq_session", ctx, why)
  else
    out.decision = record(d, { kind = step.action, lap = ctx.lap, time = ctx.time, reason = why.reason, ref = why.ref })
  end
  return out
end

-- Case B restarts the lap counter. Retain laps already used to serve a penalty. Breaches still standing are on laps
-- that count for good: their lap moves to part1Lap, or a second roll-back would read it as a lap of part 2.
function M.rebase(d, retained)
  for _, e in ipairs(d.log or {}) do if e.lap then e.part1Lap, e.lap = e.lap, nil end end
  for _, p in ipairs(d.pending) do p.notifiedLap = math.min(0, p.notifiedLap - retained) end
  if d.tlHoldUntilLap then d.tlHoldUntilLap = math.max(0, d.tlHoldUntilLap - retained) end
end

function M.jumpStart(d, ctx)                           -- NCR Ch.12 App.6 Art.7-8
  return M.penalise(d, "time", ctx, { seconds = R.jumpStart.seconds,
    penaltyPoints = R.jumpStart.penaltyPoints, reason = "false start", ref = "NCR Ch.12 App.6 Art.7" })
end

-- Call when the car passes through the pit lane. Returns the served penalty or nil.
function M.served(d, kind)
  for i, p in ipairs(d.pending) do
    if p.kind == kind then
      table.remove(d.pending, i)
      record(d, { kind = "served", what = kind })
      return p
    end
  end
end

-- Call on every lap the car completes. Unserved after R.serveWithinLaps -> R.unservedPenalty.
-- lapsUnderSC still count (NCR Ch.12 App.10 Art.2.1).
function M.onLap(d, ctx)
  for i = #d.pending, 1, -1 do
    local p = d.pending[i]
    if ctx.lap - p.notifiedLap > R.serveWithinLaps then
      table.remove(d.pending, i)
      return M.penalise(d, R.unservedPenalty, ctx, { reason = p.kind .. " not served", ref = "NCR Ch.12 App.10 Art.2.1" })
    end
  end
end

-- Chequered flag with a penalty still pending -> convert to time (App.10 Art.2.1(l), "after the race").
function M.onFinish(d, ctx)
  for i = #d.pending, 1, -1 do
    local p = table.remove(d.pending, i)
    d.timePenaltyS = d.timePenaltyS + R.lateConversion.timeS
    record(d, { kind = "time", seconds = R.lateConversion.timeS, convertedFrom = p.kind, penaltyPoints = 0 })
  end
end

return M
