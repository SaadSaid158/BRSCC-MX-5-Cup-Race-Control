# Stewarding v2: design (for review)

Status: **built** (`contact.lua`, `conduct.lua`, `stewards.lua`). Kept for the reasoning behind each rule.
References are to the NCR 2026 and the BRSCC MX-5 regs 2026 as summarised in `NCR_RESEARCH.md`. Where a reference says
"check", the exact article still has to be confirmed in the NCR before the value goes into `rules.lua`. Every value
we choose ourselves is marked **OURS**, as everywhere else.

## 0. What real BRSCC documents say (found 2026-12-01)

Sources: BRSCC Final Instructions, Oulton Park International, 25 May 2024 and 12 July 2025 (brscc.co.uk), and
REGS 2.4 (missed earlier). The answers to section 8 came from a web search; they are leads, not BRSCC rulings.

- **Judicials (FI 2024 §17, 2025 same):** "Breaches of driving standards will be firmly dealt with." The Clerk
  of the Course may keep results provisional and take judicial action later, using TV, in-car or data-logging
  evidence at their discretion. -> supports the investigation stage and decisions after the race (section 6).
- **No fixed overlap rule and no lap-1 exemption** (search, unconfirmed): Motorsport UK judges "significant
  overlap" in the circumstances; lap-1 contact is investigated like any other, though congestion can weigh.
  -> overlap threshold stays OURS; the lap-1 modifier is dropped (section 5).
- **NFA is a normal outcome:** a published Clerk of Course decision sheet (MX-5 SuperCup, Snetterton, car #73,
  qualifying) was "no further action". -> racing incidents and NFA must be common outcomes, not rare.
- **Track limits (FI 2024 §24.2):** 2nd warning flag, 3rd +5 s, 4th +10 s, 5th drive-through, 6th DSQ.
  -> exactly our ladder (confirmed).
- **Marshal recovery (REGS 2.4.2):** a car removed by mechanical means can't rejoin the session.
  -> done in races (v0.3.3+); still to do in qualifying and practice.
- **Disrupted races (REGS 2.4.1):** the CoC isn't obliged to resume or rerun a race. -> section 7.
- **Crossing the line (REGS 2.4.3):** at the end of each session, cross the finish line only once. -> new
  infringement 18.
- **Pit exit (FI 2024 §6.3.5):** don't join the circuit before the end of the blend line. -> new infringement 19.
- **Safety Car (FI 2025 §13.2):** joins from the pit lane; **at the start it may sit at the rear of the grid
  and deploy from there on lap 1.** -> our SC already runs lap 1 behind the field; let it deploy from there.
- **Standing start (FI 2024 §13.1.1):** the lap from the assembly area is the green-flag lap; cars then form the
  grid; 5 s board; red lights out 2-7 s later. -> in AC the assembly area is the pit lane. Starting the race
  from the pits may give us a real green-flag lap after all (to try in-game).
- **Second-race grids (FI 2024 §12):** unless the championship regs say otherwise, the grid comes from the first
  race's finishing order, retirements at the back in reverse order of retirement. -> check our grids put
  retirements in that order.

## 1. Goals

1. **Judge like a real Clerk of the Course and stewards**, not like a trigger. One contact is weighed on several
   pieces of evidence, not on one threshold.
2. **The same for every driver**, the player included (CLAUDE.md).
3. **You only drive.** Everything is decided automatically; the Clerk window stays a test and override tool.
4. **Explainable.** Every decision shows the offence, the evidence, the reference and why this penalty. The driver
   can read the reasoning in the Race Control window and the report.
5. **Consistent.** The same offence with the same evidence and record gets the same penalty every time.

## 2. What exists in v0.3.3

| Area | Today |
|---|---|
| Contact | `contact.lua`: rear-end or side contact, judged 3 s later on spin / speed loss -> NFA, Noted or penalty via a fixed ladder (warning, +5 s, drive-through, DSQ) |
| Track limits | NCR App.7 1.11 ladder; qualifying lap deletion |
| Yellow flags | Pass under yellow, give the place back or +10 s |
| Blue flags, pit speeding, passes after the flag, Code 60 / FCY speeding | Fixed time penalties (R.offences, OURS) |
| False start | +10 s, 0 penalty points (NCR App.6 Art.7-8) |
| Penalty points, 12-point referral, Driving Standards Policy | `stewards.lua`, `season.lua`, `standards.lua` |
| Red flag | Races only; Case A (session restart), B (re-grid), C (results declared) |

Weaknesses: contact is the only judgement and it's crude; no investigation stage (penalties land 3 s after the
contact); no record of who gained what; no lap-1 context; no red flag outside races; offences with no NCR
penalty all get the same +5 s.

## 3. Infringement catalogue

Detection uses what CSP gives every car: position, velocity, heading, speed, spline, lap, wheels off track,
collision partner and depth, damage, pit state.

| # | Infringement | Reference | Evidence in AC | Default sanction | State |
|---|---|---|---|---|---|
| 1 | Causing a collision | NCR App.7 1.8 | Contact geometry, who moved, consequence (spin, speed lost, places lost, damage) | Scaled by severity (section 5) | Exists, to be rebuilt |
| 2 | Forcing a car off the track | App.7 1.5 | Car alongside with overlap, other car pushed beyond the limits by a car moving across | Time penalty; severity scaled | New |
| 3 | More than one change of direction / not leaving a car's width | App.7 1.5 | Lateral moves of the defender while a car is within ~1 car length behind or alongside | Warning, then time | New |
| 4 | Unsafe rejoin | App.7 1.7 | Car returns from off track into the path of a car that must lift or brake hard (closing speed, gap) | Time; more if contact | New |
| 5 | Gaining an advantage off track | App.7 1.7 | Off-track excursion followed by positions or time gained | Give the place back, else time | New (track limits counts the breach today) |
| 6 | Slow, erratic or dangerous driving | App.7 1.9 | Large speed drop on the racing line with no hazard, weaving on a straight, brake-test (sudden hard braking with a car close behind) | Warning, time, up to DSQ | New |
| 7 | Reversing on track | App.7 1.12 | Negative longitudinal speed on track | Time / DSQ | New |
| 8 | Track limits | App.7 1.11 | Wheels beyond the kerb | NCR ladder | Exists |
| 9 | Overtaking under yellow | App.8 1.10 | Order change inside a yellow zone | Give back, else time | Exists |
| 10 | Ignoring blue flags | App.8 1.7c, App.7 1.5 | Waved blue at 3 posts | Time (OURS) | Exists |
| 11 | Safety Car: overtaking, or more than 5 car lengths behind | App.8 2.6 | Order change under the SC; gap to the car ahead | Overtake: time and penalty points (App.12 1.2b); gap: warning then time | Overtake exists, gap new |
| 12 | Code 60 / FCY speeding or overtaking | App.8 3.5 / 4.5-4.6 | Speed over the limit; order change | Time | Speeding exists, overtaking via the pass check |
| 13 | Pit lane speeding | REGS 2.7.4 | Speed in the pit lane before the exit line | Time (OURS) | Exists |
| 14 | False start | App.6 Art.7-8 | Moved off the slot before lights out | +10 s, 0 points | Exists |
| 15 | Passing after the chequered flag | REGS 2.8 II | Order change after the flag | Time (OURS) | Exists |
| 16 | Ignoring the black flag / black-orange | App.8 1 (check the exact article) | Not in the pit lane within the laps allowed | DSQ | Partial |
| 17 | Unsafe release from the pits | check the NCR | AC drives AI pit stops itself, so only the player can be judged | Time | Not feasible for AI; player only |
| 18 | Crossing the finish line more than once at the end of a session | REGS 2.4.3 | Lap count rising after the flag | Time (OURS) | New |
| 19 | Joining the circuit before the end of the pit-exit blend line | FI §6.3.5 | Pit-exit spline vs the blend-line point (per track) | Time (OURS) | New; needs the blend-line point per track |

## 4. Evidence: the incident file

Every incident gets a file, like a real stewards' report:

- **Who and where:** cars involved, lap, corner name (from the marshal posts), session time.
- **Before:** each car's position and the order, speed, line across the track, overlap at the corner entry (how
  far alongside: 0 = nose to tail, 1 = fully alongside), who was ahead at the turn-in point.
- **The moment:** closing speed, which car moved across and how fast, contact depth.
- **After (3-5 s):** spin, speed lost, cars that went off, damage taken, **positions gained or lost by each car**.
- **Context:** lap 1 / restart (more tolerance, OURS), under yellow / SC (stricter), the driver's previous
  decisions this meeting.
- **Baseline:** each car's normal speed and braking point at that corner from its own clean laps, so "braked
  very early" and "turned in late" are measured against that driver, not a fixed number.

## 5. Judgement: severity, not triggers

Each incident is scored instead of matched against one rule.

**Responsibility.** Who is mainly to blame, from the overlap and line rules real stewards use:
- The car behind is responsible unless the car ahead moved across or braked abnormally.
- Alongside: the car with **a significant overlap at turn-in** is entitled to racing room (overlap threshold OURS).
- A car that moves across onto a car already there is responsible.
- Both share it, or neither is to blame -> **racing incident**.

**Severity.** 0-4 from the consequence:
- 0: no effect -> NFA
- 1: minor effect, no places lost -> Noted / warning
- 2: a car lost a place or went off -> time penalty
- 3: a car spun or retired, or several cars affected -> larger time penalty or drive-through
- 4: dangerous (high-speed impact, repeated, deliberate) -> DSQ, referred under the Driving Standards Policy

**Modifiers (all OURS):** under yellow or the SC +1; a repeat offence in the same meeting +1; the offender gained
a place and gave it back -1. No lap-1 exemption (section 0), but first-lap congestion is part of the evidence: a
chain-reaction contact behind an earlier incident points the responsibility at the first car.

**Sanction table.** Severity maps to a penalty within NCR Ch.2 Annexe A (time up to 60 s, places up to 10,
DSQ) and its penalty points (App.12 1.5: time 3, DSQ 4). Proposed (OURS, for review):

| Severity | Race | Qualifying | Practice |
|---|---|---|---|
| 1 | Warning (black/white) | Warning | Noted |
| 2 | +5 s | Lap deleted | Reprimand |
| 3 | +10 s or drive-through | 3-place grid penalty | Reprimand |
| 4 | DSQ | DSQ from the session | DSQ from the session |

Penalty points follow the sanction automatically (App.12). A second offence of the same kind moves up one step.

## 6. Process: noted, investigated, decided

Like real race control, decisions aren't instant:

1. **Incident noted** (shown on the HUD, as the TV-style "INCIDENT NOTED - CARS 12, 7").
2. **Under investigation** once the consequence is known (3-5 s).
3. **Decision** within one lap: "No further action", "Racing incident", or the penalty with its reason.
4. **After the race** for anything that can't be served in time: time added, as now (App.10 2.1l).

The HUD shows only what a driver would actually be told; the Race Control window and report show the full
incident file.

## 7. Red flags, case by case

| Session | What happens | Reference |
|---|---|---|
| Race, fewer than 2 laps | Case A: no contest, restart from the original grid | REGS 2.6.2 |
| Race, 2 laps to under 75% | Case B: restart from the order one lap before | REGS 2.6.3 |
| Race, 75% or more | Case C: results declared one lap before the red | REGS 2.6.4 |
| Race that can't be restarted (time, conditions) | Results as Case C, or no result if under the minimum | check the NCR |
| Qualifying / practice | Cars return to the pit lane, the clock keeps running, the session resumes from the pit exit | REGS 2.6.1 (pit lane); clock rule: check the NCR |
| Any race | The CoC isn't obliged to resume or rerun it | REGS 2.4.1 |
| Red flag shown with a lap time in progress | That lap doesn't count | check the NCR |

Automatic triggers stay as now (3 cars stopped on track for 30 s, OURS), plus one: a car stopped in a dangerous
place (on the racing line just after a blind crest or corner) for longer than the marshals can deal with under the
SC (OURS).

## 8. Questions for you

1. **Overlap rule:** how far alongside does a car have to be at turn-in to be owed room in the BRSCC MX-5 field?
   Half a car? Front wheels level with the other car's rear wheels?
2. **Lap 1:** are stewards more lenient on lap-1 contact in the MX-5 Championship, or is that just TV?
3. **Racing incidents:** how often do you see "racing incident, no further action" against an actual penalty?
4. **Sanction table:** do the steps in section 5 look like what you've seen handed out (e.g. +5 s for a
   punt that costs a place)?
5. **Do you have the Final Instructions** or a stewards' decision sheet from a past BRSCC meeting? It would
   settle several OURS values.

## 9. Build plan

**Progress (2026-12-01, not yet run in-game):** steps 1 and 2 are built for car-to-car contact
(`contact.lua`: responsibility, severity 0-4 with the yellow/SC and repeat modifiers, sanctions per session
with REGS 4.2.2; race control: noted -> under investigation -> decision with reasons). REGS 4.2.2(iii)
(not classified -> grid penalty next race) and REGS 2.3.5 / 2.4.3 (cross the line once) are in. Qualifying
sanctions are grid penalties (REGS 4.2.2), not deleted laps as section 5 first proposed.
Step 3 is built too (`conduct.lua`): weaving, forcing off, unsafe rejoin, places gained off the track (give
back within a lap), brake tests, reversing and the Safety Car gap, on the same severity scale. Weaving and
forcing off need `ac.worldCoordinateToTrack` (lateral position), so they're unit-tested only; the sim has no
lateral position. Not run in-game.


1. **Incident file and investigation process** (section 4 and 6): the data and the HUD states. Pure logic + sim.
2. **Responsibility and severity scoring** (section 5) replacing `contact.lua`'s single judgement. Unit tests with
   recorded contact cases.
3. **New infringements 2-7 and 11 (gap)**, one at a time, each with unit and sim tests.
4. **Red flags in qualifying and practice** (section 7). This moves cars, so an in-game check right away.
5. Tune the OURS values from real in-game contacts (the CSP log already records every contact's evidence).
