# In-game test plan: v0.4.0

The one in-game run before tagging v0.4.0. About 20-30 minutes. Everything in here passes the unit tests and both
sims; what's left is how AC's AI and physics actually behave.

**How to read results:** almost everything is checked in the CSP log, not on screen:
`Documents/Assetto Corsa/logs/custom_shaders_patch.log`, lines containing `BRSCC RC`. Note it doesn't stream with
`tail -f` on this PC; poll it with an until-loop instead.

## Setup
- App installed (copy `src/brscc_race_control/*` and `manifest.ini` into `<AC>/apps/lua/brscc_race_control/`). Never
  copy files in while a race is running: CSP reloads the app and the session's ledger is lost.
- **Settings > Testing > Test driver** ticked (it's remembered; "TEST DRIVER ON" shows at every session start).
- Easiest route for a race with the Safety Car: **Race Control window > Start test meeting** (3 min qualifying, 3-lap
  races, never counted). For the Safety Car steps, races need **at least 8 laps**: edit `LAPS=` and `RACE_LAPS=` in
  `Documents/Assetto Corsa/cfg/race.ini` before launching, or start a normal meeting with longer races.
- If AC wasn't launched by Content Manager, the meeting's relaunch only writes race.ini: start `acs.exe` yourself.
- Click positions that worked at 2240x1400: Drive (49,175); app list (2215,22) after moving the mouse to the right
  edge; Settings (2094,130); Race Control (2094,290).

## 1. Standing start (REGS 2.5)
| Step | Expect |
|---|---|
| Press Drive; watch the HUD during AC's countdown | 5 SEC BOARD, then RED LIGHTS; log `Lights out - race start` at AC's start |
| | No `false start` for a car that didn't move; no `stopped/off` yellows on the grid |

## 2. Safety Car (REGS 2.12, NCR App.8 Art.2) - the main item
| Step | Expect (log) |
|---|---|
| Lap 1 | The SC follows the field, pits on its own: `Safety Car held in the pit lane, ready (lap 1)` |
| Wait 4+ minutes | The SC is still there (no `retired`) |
| Settings > Testing > **Stop my car on track** | `Incident: <you> stopped/off ... yellow flags`, then after 12 s `SAFETY CAR deployed` (automatic, **no** RACE CONTROL TEST / void) |
| | `SC diag` lines: **speed rising, pitlane=false within ~15 s**. If speed stays 0: the forced-braking hold (R.sc.holdS) doesn't release - the open bug |
| Watch the field | The car right behind the SC runs at ~100 km/h; the rest close up to it; nobody passes the SC |
| 40 s after the SC came out | `<you> recovered (released) under the Safety Car` |
| Hazards cleared | `Safety Car lights off - in this lap`, the SC pits at the end of that lap, `Green flag` at the line |
| After the green | The SC is held in the pit lane again, ready for the next one |

## 3. Clerk of the Course window and the void
| Step | Expect |
|---|---|
| App list > **BRSCC Clerk of the Course** | Buttons in fixed places: Deploy the Safety Car, Safety Car in this lap, Red flag, Code 60 / FCY (n/a when not in use) |
| Press Deploy | `RACE CONTROL TEST (...) - this session's results will not count`; Results panel says VOID |
| Red flag on lap 1 (Case A) | `Case A: no contest`, AC restarts the race; `the restarted race will not count either` |

## 4. Code 60 (NCR App.8 Art.3)
| Step | Expect |
|---|---|
| Settings > Rules > neutralisation **Code 60**; in a race, Clerk window > **Code 60** | `CODE 60 in 15 s`, then `CODE 60 - 60 km/h`; purple board on the HUD |
| | The AI drops to ~60 km/h; no overtaking; a car over 65 km/h for 2 s gets +10 s |
| Hazards gone | `Prepare to go green`, then `Green flag`; the AI back to race pace |
| Switch neutralisation back to **SC** afterwards | |

## 5. Stewarding v2 (docs/STEWARDING_V2.md)
Just race with the test driver for a few laps and read the decisions. For each, check the verdict is believable:
- `Incident noted` (only if you're involved) -> `Under investigation` -> `Incident ... : <car> responsible, penalty - <reasons>` or `racing incident` / `no further action`.
- Severity 1 = warning, 2 = +5 s, 3 = +10 s, 4 = DSQ (race).
- Conduct offences: `weaving`, `forced it off`, `rejoined in front of`, `give the place back`, `braked abnormally hard`, `reversing`, `5 car lengths`. **Note any that look wrong**: those are the thresholds to tune (R.contact, R.conduct). Weaving and forcing off are only unit-tested so far.

## 6. Pit lane and marshals
| Step | Expect |
|---|---|
| Testing > **Send a car into the pits** | No `pit lane speeding` for accelerating out past the limit line |
| Testing > **Stop a car on track**, leave it 60 s | `car recovered by the marshals - out of the race (REGS 2.4.2)`; it stays parked |

## 7. Experiment: a real green-flag lap
BRSCC Final Instructions: the lap from the assembly area is the green-flag lap. In AC the assembly area is the pit
lane. Try a race that starts from the pits (CM or race.ini) and see whether the field can drive out, round, and form
up on the grid. If it can, the green-flag lap (REGS 2.5.2) may be possible after all.

## Afterwards
- Note every failure in `docs/HANDOFF.md` §5 and fix it (in-game re-check for anything that moves cars).
- All passed: bump VERSION to 0.4.0 (manifest.ini and brscc_race_control.lua), `scripts/package.sh`, push, tag
  `v0.4.0`.
