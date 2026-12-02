# In-game test plan: v0.5.0

What's new since v0.4.1 and only proven by the unit tests and the sim. About 20 minutes. Read results from
`Documents/Assetto Corsa/logs/custom_shaders_patch.log`, lines with `BRSCC RC` (poll it; it doesn't stream).

## Setup
- App installed; **Settings > Testing > Test driver** ticked; Rules > neutralisation **Safety Car**.
- Qualifying: Race Control window > **Start test meeting** (3 min qualifying). For a longer qualifying set
  `DURATION_MINUTES` in `Documents/Assetto Corsa/cfg/race.ini` (TYPE=2) before launching.

## 1. Qualifying red flag (REGS 2.6.1, 2.3.1) - the main item
| Step | Expect (log) |
|---|---|
| Settings > Testing > **Stop a car on track**, wait 20 s | `RED FLAG - session stopped ... return to the pit lane`; red HUD board |
| Watch the AI | They slow to ~60 km/h and pit; in their boxes they **stay** (held, not retired) |
| 60 s after the stop | `<car>: car recovered by the marshals - out of the session (REGS 2.3.4)`; it stays parked |
| Circuit clear 20 s, red out at least 60 s | `GREEN - the session resumes`; **the AI leave their boxes and lap again** (the open question: AC may not release a car held in its box) |
| Results | The lap each car was on when the red came out isn't counted (deleted in qualifying) |
| Clerk window in qualifying | Only **Red flag** shown; pressing it reds the session and voids it |

## 2. Safety Car regressions (v0.4.1 behaviour, now through neutral.lua)
| Step | Expect |
|---|---|
| Race, stop a car after lap 1 | SC out at once; `waved past the Safety Car` for cars ahead of the leader; queue leader-first |
| While the queue forms | No `more than 5 car lengths` warnings for cars still catching up |
| Scenario car | Steers to the edge of the track as it slows (the field shouldn't stop behind it) |

## 2b. Safety Car fixes from the review (2026-12-02)
| Step | Expect |
|---|---|
| Queue behind the SC for a lap | Cars ~2-3 lengths apart, no big gaps opening after corners; few or no `5 car lengths` warnings |
| The SC in corners | Doesn't pull away from the queue lead (grip 1.0) |
| Lap 1 | The racing field can't hit the SC (collisions off until it parks) |
| SC deployed | The SC body flashes amber; stops at lights-off |
| Leader pits under the SC | No chain of wave-bys of P2, P3... |
| Red flag while a car is being waved | Waved cars and the SC back on the racing line to the grid |
| Experiment (review D) | `physics.setAICarPosition` on the SC at lap 0: does it keep its AI? If yes, no lap-1 drive-round |

## 3. Test driver
| Step | Expect |
|---|---|
| Send the test driver's car through the pit lane / to the flag | Braked to 60 in the pit lane; no cool-down passing penalties |

## Afterwards
Failures into `docs/HANDOFF.md`, fix, re-check anything that moves cars. All passed: VERSION 0.5.0, package, tag.
