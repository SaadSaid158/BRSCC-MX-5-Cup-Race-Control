-- conduct.lua: driving-standards offences without contact (stewarding v2, docs/STEWARDING_V2.md section 3).
-- Pure logic, no CSP API. Fed every frame with each car's state; returns offences for race control to decide
-- with the same severity scale and sanctions as contact (contact.lua: CT.sanction).
--
--   weaving        more than one change of direction while defending (NCR Ch.12 App.7 1.5)
--   forcing_off    moving across onto a car alongside so that it goes off the track, no contact (App.7 1.5)
--   unsafe_rejoin  rejoining from off the track into the path of a car that has to brake hard (App.7 1.7)
--   advantage      gaining places off the track and not giving them back within a lap (App.7 1.7)
--   brake_test     braking abnormally hard with a car close behind (App.7 1.9)
--   reversing      reversing on the track (App.7 1.12)
--   sc_gap         more than 5 car lengths behind the car ahead under the Safety Car, not closing (App.8 2.6)
--
-- Every threshold is ours (R.conduct, OURS): the NCR describes the offences, not how to measure them.
-- "Normal" speed for a car at a point is its own lowest clean-lap speed there, so a car isn't penalised for
-- braking where it always brakes.
local R = require("rules")

local M = {}
local BINS = 200

function M.new()
  return { cars = {}, base = {} }
end

local function car(st, i)
  local c = st.cars[i]
  if not c then
    c = { hist = {}, offT = 0, onT = 0, wasOff = false, rev = 0, weave = nil, flagged = {}, scGapT = 0 }
    st.cars[i] = c
  end
  return c
end

local function bin(spline) return math.floor((spline % 1) * BINS) end

-- the car's own lowest clean-lap speed at this point (nil until it has one)
function M.normal(st, i, spline)
  local b = st.base[i]
  return b and b[bin(spline)] or nil
end

-- Record a clean racing sample (call only when the car isn't under any flag, cap or hazard).
function M.learn(st, i, spline, kmh)
  st.base[i] = st.base[i] or {}
  local k = bin(spline)
  local cur = st.base[i][k]
  if not cur or kmh < cur then st.base[i][k] = kmh end
end

-- Has another car just moved across onto this one, alongside? (forcing off, App.7 1.5: the victim has its reason, 1.6)
function M.squeezed(st, id, now)
  for i, c in pairs(st.cars) do
    local q = c.squeeze
    if i ~= id and q and q.other == id and now - (q.closeT or -math.huge) <= R.conduct.excuseWithinS then return true end
  end
  return false
end

local function prog(s) return s.lap + s.spline end

-- speed lost over the last R.conduct.brakeWindowS
local function speedDrop(c, now)
  local maxv
  for _, h in ipairs(c.hist) do if now - h.t <= R.conduct.brakeWindowS then maxv = math.max(maxv or 0, h.kmh) end end
  local last = c.hist[#c.hist]
  return (maxv and last) and (maxv - last.kmh) or 0
end

-- The car this one must let back past after gaining a place off the track, or nil.
function M.owes(st, i)
  local c = st.cars[i]
  return c and c.gained and next(c.gained) or nil
end

-- cars: i -> { spline, lap, kmh, fwdMs (speed along its heading, - = reversing), lat (-1..1 across the track,
--   nil if unknown), yawDegS, off (all four wheels off), eligible (racing: not in the pits, finished, parked),
--   calm (no flag, cap or hazard affects it) }
-- ctx: { now = s, L = track length m, sc = bool (Safety Car on track), scLead = car id first behind it,
--   waved = { [id] = true } cars being waved past the SC }
-- -> { {kind=, car=, other=, severity=, reason=, ref=, giveBack=bool}, ... }
function M.update(st, cars, dt, ctx)
  local C, L, now, out = R.conduct, ctx.L, ctx.now, {}
  local function emit(kind, i, other, sev, reason, ref)
    out[#out + 1] = { kind = kind, car = i, other = other, severity = sev, reason = reason, ref = ref }
  end

  -- nearest car behind / ahead on the road, within m metres
  local function nearest(i, dir, m)
    local s, best, bj = cars[i], nil, nil
    for j, o in pairs(cars) do
      if j ~= i and o.eligible then
        local d = dir * (prog(o) - prog(s)) * L
        if d > 0 and d <= m and (not best or d < best) then best, bj = d, j end
      end
    end
    return bj, best
  end

  for i, s in pairs(cars) do
    local c = car(st, i)
    c.hist[#c.hist + 1] = { t = now, kmh = s.kmh }
    while #c.hist > 0 and now - c.hist[1].t > C.brakeWindowS + 0.5 do table.remove(c.hist, 1) end

    if s.eligible then
      -- reversing (App.7 1.12)
      c.rev = (s.fwdMs < -C.reverseMs and not s.off) and c.rev + dt or 0
      if c.rev >= C.reverseForS and not c.flagged.reversing then
        c.flagged.reversing = true
        emit("reversing", i, nil, 1, "reversing on the track", "NCR Ch.12 App.7 1.12")
      elseif c.rev == 0 then c.flagged.reversing = nil end

      -- weaving (App.7 1.5): count lateral moves on a straight while a car is close behind
      local j = nearest(i, -1, C.defendM)
      if j and s.lat and math.abs(s.yawDegS or 0) < C.straightYawDegS then
        local w = c.weave
        if not w or w.other ~= j then w = { other = j, anchor = s.lat, dir = 0, moves = 0 }; c.weave = w end
        local d = s.lat - w.anchor
        if math.abs(d) >= C.moveLat then
          local dir = d > 0 and 1 or -1
          if dir ~= w.dir then w.moves, w.dir = w.moves + 1, dir end
          w.anchor = s.lat
          if w.moves > C.maxMoves and not w.flagged then
            w.flagged = true
            emit("weaving", i, j, 1, "more than one change of direction defending", "NCR Ch.12 App.7 1.5")
          end
        end
      elseif not j then c.weave = nil end

      -- forcing off (App.7 1.5): a car alongside goes off as this one moves across onto it
      if s.lat then
        for j2, o in pairs(cars) do
          if j2 ~= i and o.eligible and o.lat and math.abs(prog(o) - prog(s)) * L < R.carLengthM
              and math.abs(o.lat - s.lat) < C.alongsideLat then
            local prev = c.prevLat
            local towards = prev and ((s.lat - prev) / dt) * ((o.lat > s.lat) and 1 or -1) or 0
            if towards > C.squeezeLatS and not o.off then
              local closeT = c.squeeze and c.squeeze.other == j2 and c.squeeze.closeT or nil
              if math.abs(o.lat - s.lat) <= C.excuseLat then closeT = now end
              c.squeeze = { other = j2, t = now, closeT = closeT }       -- the other car was on the track when squeezed
            end
          end
        end
        local q = c.squeeze
        if q and now - q.t <= C.squeezeWindowS and cars[q.other] and cars[q.other].off and not q.flagged then
          q.flagged = true
          emit("forcing_off", i, q.other, 2, "moved across onto a car alongside and forced it off the track", "NCR Ch.12 App.7 1.5")
        end
      end
      c.prevLat = s.lat

      -- brake test (App.7 1.9): hard braking well below its own normal speed here, a car close behind
      local behind = nearest(i, -1, C.brakeTestBehindM)
      local norm = M.normal(st, i, s.spline)
      -- its slowest normal speed over the next metres: braking a few metres early for a hairpin is no brake test
      -- (seen in-game, Cadwell: two cars penalised at the same one, where the whole field brakes to 30 km/h)
      for m = 10, C.brakeTestCornerM, 10 do
        local n = norm and M.normal(st, i, (s.spline + m / L) % 1)
        if n and n < norm then norm = n end
      end
      -- braking for a slow car ahead has its reason (seen in-game, Cadwell: coming up to a queue at 30 km/h)
      -- (on the road, whatever lap it's on)
      local slow = false
      for j, o in pairs(cars) do
        if j ~= i and o.eligible and ((o.spline - s.spline) % 1) * L <= C.brakeTestAheadM and o.kmh <= s.kmh + 5 then slow = true end
      end
      if behind and not slow and s.calm and norm and s.kmh < norm * C.brakeTestFraction and s.kmh >= C.brakeTestMinKmh
          and speedDrop(c, now) >= C.brakeTestDropKmh and not c.flagged.brake then
        c.flagged.brake = now
        emit("brake_test", i, behind, 3, "braked abnormally hard with a car close behind", "NCR Ch.12 App.7 1.9")
      elseif c.flagged.brake and now - c.flagged.brake > 10 then c.flagged.brake = nil end

      -- off the track: advantage (App.7 1.7) and unsafe rejoin (App.7 1.7)
      if s.off then
        c.offT, c.onT = c.offT + dt, 0
        if not c.wasOff then
          c.wasOff = true
          c.aheadAtOff = {}
          for k, o in pairs(cars) do
            local d = (prog(o) - prog(s)) * L
            if k ~= i and o.eligible and d > 0 and d < C.advantageM then c.aheadAtOff[k] = true end
          end
        end
      else
        if c.wasOff and c.offT >= C.offMinS then
          c.rejoin = { t = now }
          c.gained = nil
        end
        c.wasOff, c.offT, c.onT = false, 0, c.onT + dt
        -- unsafe rejoin: a car behind had to brake hard right after it came back
        local r = c.rejoin
        if r and now - r.t <= C.rejoinWindowS then
          local k, dk = nearest(i, -1, C.rejoinBehindM)
          if k and not cars[k].off then
            local ck = car(st, k)
            local nk = M.normal(st, k, cars[k].spline)
            if speedDrop(ck, now) >= C.rejoinBrakeKmh and (not nk or cars[k].kmh < nk * C.rejoinFraction) and not r.flagged then
              r.flagged = true
              emit("unsafe_rejoin", i, k, 2, ("rejoined in front of a car %.0f m behind that had to brake hard"):format(dk),
                "NCR Ch.12 App.7 1.7")
            end
          end
        elseif r and now - r.t > C.rejoinWindowS then
          -- after the rejoin: places gained off the track must be given back within a lap
          if c.aheadAtOff and not c.gained then
            c.gained = {}
            for k in pairs(c.aheadAtOff) do
              if cars[k] and prog(cars[k]) < prog(s) then c.gained[k] = prog(s) end
            end
            for k in pairs(c.gained) do
              out[#out + 1] = { kind = "give_back", car = i, other = k, giveBack = true,
                reason = "gained a place off the track: give it back", ref = "NCR Ch.12 App.7 1.7" }
            end
          end
          c.rejoin = nil
        end
        if c.gained then
          for k, p0 in pairs(c.gained) do
            if not cars[k] or not cars[k].eligible then c.gained[k] = nil                 -- in the pits or out: nobody to give it to
            elseif prog(cars[k]) > prog(s) then c.gained[k] = nil                         -- given back
            elseif prog(s) - p0 >= 1 then                                           -- a lap later, still ahead
              c.gained[k] = nil
              emit("advantage", i, k, 2, "gained a place off the track and didn't give it back", "NCR Ch.12 App.7 1.7")
            end
          end
          if next(c.gained) == nil then c.gained = nil end
        end
      end

      -- Safety Car gap (App.8 2.6): in the queue, more than 5 car lengths behind and not closing
      if ctx.sc and i ~= ctx.scLead then
        local k, gap = nearest(i, 1, 400)
        local maxGap = R.scMaxGapCarLengths * R.carLengthM + C.scGapToleranceM
        local closing = c.prevGap and gap and (c.prevGap - gap) / dt or 0
        -- judged only once it has lined up (2.6 "line up behind"): a car still catching the queue, or one
        -- waved past the SC going round to the back (2.7), isn't dropping back (OURS; seen in-game: the
        -- whole field was warned while the queue formed)
        if ctx.waved and ctx.waved[i] then c.scQueued = false
        -- in the queue only once the car it's behind is, and the first one once it's up with the Safety Car: close to another car still on its way there isn't lined up
        -- (seen in-game 2026-12-23, Silverstone: nine cars warned while they were catching up)
        elseif gap and gap <= maxGap and ((k == ctx.scLead and ctx.scLeadClose ~= false) or car(st, k).scQueued) then c.scQueued = true end
        if c.scQueued and gap and gap > maxGap and closing < C.scClosingMs then c.scGapT = c.scGapT + dt else c.scGapT = 0 end
        c.prevGap = gap
        if c.scGapT >= C.scGapForS and not c.flagged.scGap then
          c.flagged.scGap = true
          emit("sc_gap", i, k, 1, "more than 5 car lengths behind under the Safety Car", "NCR Ch.12 App.8 2.6")
        end
      else
        c.scGapT, c.prevGap = 0, nil
        if not ctx.sc then c.flagged.scGap, c.scQueued = nil, nil end
      end
    else
      c.rev, c.weave, c.squeeze, c.prevLat = 0, nil, nil, nil
    end
  end
  return out
end

return M
