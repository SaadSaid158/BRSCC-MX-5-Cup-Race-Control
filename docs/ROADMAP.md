# Roadmap

Each milestone is a complete feature release.
- It's built, tested end to end in the simulator, and then tested in-game before the next one starts.
- Bug fixes go into the milestone they belong to.
- The goal for v1.0 is a full 2026 BRSCC MX-5 season you can race offline.

## Done
- **v0.1:**
  - marshal sectors and yellow flags;
  - AI that obeys yellows;
  - overtaking under yellow;
  - the track-limits ladder;
  - drive-through and black flag;
  - reports.
- **v0.2:**
  - the Practice HUD;
  - the settings window;
  - automatic marshal posts;
  - gap timing;
  - the AI pit guard;
  - compatibility with older CSP versions.

## M1 · v0.3: Race meeting (done: v0.3.2)
*A BRSCC meeting is qualifying followed by 3 races (REGS 2.3.3). This makes it one connected event instead of separate CM sessions.*
- A meeting file that remembers the event across sessions: the track, the session order, results, penalties and points.
- **Qualifying rules:**
  - at least 3 laps to qualify (REGS 2.3.2);
  - laps deleted for track limits or a double yellow;
  - grid penalties carried to the race.
- **Grids:**
  - race 1 from qualifying;
  - race 2 from race 1's result;
  - race 3 from race 2's result.

  The app records the grid slots and puts each car in its correct slot (`physics.setCarPosition`). Option: relaunch AC between sessions with a generated race.ini (`ac.restartAssettoCorsa`).
- **Classification:** the official order with time penalties applied, classified vs not classified, PROVISIONAL → FINAL, and points per race.
- An in-game **results window** for each session and for the meeting.

## M2 · v0.4: Race procedures (done: v0.4.0 / v0.4.1)
- *Status (2026-12-02):* standing start on AC's own grid start, jump starts, blue flags, cool-down, pit speeding (AI held to the limit in the pit lane), red flag Case A (AC restart) and Case B (AC relaunch, ledger carried, NCR 9.1f roll-back): all verified in-game. The green-flag lap is still dropped (AC can't re-grid; a pit-lane start may bring it back).
- **Standing start (REGS 2.5):**
  - the 1-minute and 30-second boards;
  - the green flag lap, with the AI holding grid order;
  - forming up on the grid;
  - the 5-second board;
  - red lights out 2–7 s later.
- **Jump starts:** +10 s (NCR App.6 Art.7). **Pit-lane starts:** REGS 2.5.3.
- **Blue flags:** stationary and waved. Lapped AI yield, and ignoring blue flags is reported.
- **Chequered flag:** the cool-down lap with no overtaking, then into the pit lane and parc fermé (REGS 2.8).
- **Pit lane:** speeding detection at 60 km/h.

## M3 · v0.5: Neutralisations and the other sessions
- *Status (2026-12-02):* the Safety Car verified in-game in v0.4.1: out at once, cars between it and the leader waved by (NCR App.8 2.7), queue, lights off, green, re-held. Code 60 verified; FCY wired. Built for v0.5.0, not yet in-game: practice / qualifying red flags (back to the pit lane, AI held in their boxes, laps under the red don't count, REGS 2.6.1 / 2.3.1) and marshal recovery in every session (REGS 2.3.4). See `docs/TEST_PLAN_v0.5.0.md`.
- **Safety Car (NCR App.8 Art.2):**
  - deployment and SC boards;
  - the AI queue at 5 car lengths or less;
  - no overtaking;
  - lapped cars waved past when ordered;
  - the pit lane open;
  - lights out, then the restart at the line;
  - a race run entirely behind the SC is null and void.
- **Red flag (REGS 2.6):**
  - the field stops on the grid;
  - **Case A**: no contest, restart from the original grid;
  - **Case B**: the race resumes from the order one lap before the stoppage;
  - **Case C**: results declared one lap before the stoppage.
- **Code 60** as a per-event option (NCR App.8 Art.3).

## M4 · v0.6: Stewarding
- **Contact judgements:** the evidence (positions, speeds, line, who was ahead) goes to a verdict of NFA, Noted or a penalty, and the reasons are logged.
- Penalty points and the 12-point ban (NCR Ch.2 App.12).
- **The BRSCC Driving Standards Policy:** Yellow and Red Warnings, review outcomes, and exclusion from the next round, the same for every driver.
- *Progress (2026-11-30):* contact judgements in-game (contact.lua, sim 10c), the 12-point referral and the 2026 Driving Standards Policy (standards.lua) in the meeting and season. Not yet run in-game.
- *Progress (2026-12-01):* **stewarding v2** (`docs/STEWARDING_V2.md`): contact by responsibility and severity with REGS 4.2.2 sanctions and a noted -> investigating -> decided process; offences without contact (`conduct.lua`); REGS 4.2.2(iii), 2.3.5/2.4.3, 2.4.2. Built and sim-tested; tuning needs the v0.4.0 in-game run (`docs/TEST_PLAN_v0.4.0.md`).

## M5 · v0.7: Championship
- *Status (2026-12-09, not yet in-game):* the season is wired in. Race Control window: start the 2026 season
  (this field of drivers, tagged for the Masters / Rookie trophies), then each calendar event in turn as a
  championship meeting (its race count, excluded drivers left out); a finished event's races become rounds;
  standings with drops, penalty-point deductions and NCR Ch.4 App.3 Art.4 tie-breaks; trophy leaders. Calendar
  circuits not in AC run at the loaded track (OURS). *2026-12-10 (v0.5.3, sim only):* the BRSCC Championship
  window: standings (gross less penalty points mid-season, net with drops beside it; net once the season's over:
  OURS, the regs only define the final score), round-by-round places and positions, each driver's record
  (wins, podiums, penalty points, Driving Standards warnings, eligibility), Masters / Rookie tables.
- The season file and the 2026 calendar.
- Standings with the 3 worst scores dropped, and the ×3 deduction for penalty points (REGS 1.6, 4.2.4).
- The Masters and Rookie trophies.
- A championship window with standings, history and each driver's record.
- Settings and marshal-post maps for each calendar track (as the track mods become available).

## M6 · v0.8: Race mode and polish
- The full realistic Race HUD:
  - light panels;
  - the start-line board sequence;
  - pit-board styles;
  - real race numbers from the car skins.
- A final pass on the UI design, plus an option for briefing sheets and Final Instructions for each event.

## v1.0
A full 2026 season, playable from start to finish. Released 2026-12-23.
