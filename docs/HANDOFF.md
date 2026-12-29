# Handoff: BRSCC MX-5 Cup Race Control

**Last updated:** 2026-12-29 (v1.0.5).

### 2026-12-29 | v1.0.5: readable windows, plain settings, MIT licence

- The four control windows draw a solid background and an edge round boxes and buttons (`hud_broadcast.lua` M.window): the
  HUD showed through the text and an unticked box couldn't be seen. Seen in-game.
- Settings > Display and Rules reworded and regrouped; "Show everything" only shows in developer mode.
- **MIT licence** (Saad's choice) for the app. The cars are not covered.
- Saad has dropped the full race weekend from Content Manager as a condition for the listing: publish, then fix what people report.
- **Later (Saad's idea):** other series (GT3, NLS, GT World Challenge, Formula 1) as separate downloads, not one big app.
- **A blue flag at every start:** a car still behind the line has nearly a whole lap more by lap count + position than one
  that has just crossed it. Only a car with a lap done can be lapping (test in `tests/sim.lua`; not run in-game since).
- Session starts: messages wait 1 s to see whether our panel is open, or AC's bar covered the start lights. No opening
  message on the grid: AC draws its own start lights there and nothing in CSP hides them.
- The countdown in the pits wins over a yellow or a Safety Car still coming in (not seen in-game since).
- Listing pictures and text are in `dist/overtake/` (not in git); three of the pictures are in `docs/images/`.
- Not looked at in-game: the Rules tab after the rewording.
- Tests: 558 unit, 209 simulator (208 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-29 | Getting ready for a public listing

- Saad's goal now: no new features; tidy, polish and list it on OverTake. `CHANGELOG.md` and a bug form are new; the finished
  test plans and the old HUD mockups are gone (in the git history).
- **A race weekend started from Content Manager** at Cadwell Park with v1.0.4: qualifying ran and was recorded, race 1 loaded
  by itself, and AC was closed during it. So the cool-down lap from Content Manager, and Content Manager reading
  `out/race_out.json`, are **still not tested**. The meeting is saved at race 1.
- Open for the listing: a licence (none yet), OverTake's upload rules (its pages refuse automated reading), clean
  screenshots, an install on another PC.

### 2026-12-29 | v1.0.4: a cool-down lap (REGS 2.8)

- **Race control waves the chequered flag itself** (`raceend.lua`): the leader at the line once the time is up, every other
  car at its own next crossing. AC gets a race 15 minutes longer (R.overtimeMin, OURS) and never sees the end; the real
  length is in race.ini as SESSION_0 BRSCC_RACE_MINUTES. Timed races that race control launches only: lap races and
  races started straight from Content Manager still end AC's way (v1.0.2). `Settings > Rules` turns it off.
- The next session waits until the driver is in the pit lane, has stopped for 20 s, or after 5 minutes. Then the HUD counts down
  to it. Finishing places are fixed at the line. The AI slows by distance past the line and is held in its box.
- **AC's own clock reads 15 minutes too long** in these races, in every Kunos app. Saad accepted that.
- **After the last race** AC never shows its results screen. Race control writes the official result, penalties included, to
  `out/race_out.json` (`raceout.lua`), and the Race Control window has "Leave the track". **Not yet:** that Content Manager
  reads it.
- **Seen in-game** at Silverstone International, one-minute races, the AI driving the player's car: a throwaway two-race
  meeting from flag to pits to the next race and the official result. **Not yet:** a person driving it, a 20-minute race, a
  meeting launched from Content Manager, other circuits, a red flag or Safety Car near the end.
- A finished AI car within 25 m of another eases off (`RE.followKmh`): before that two or three a race got +5 s for passing after
  the flag. None in the one race run since.
- Tests: 558 unit, 206 simulator (205 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-29 | v1.0.3: one design for every flag

- Every signal is now the same waving flag on a pole, or the same square board, at every circuit (Saad: the flags weren't
  consistent). It was a mix: an LED panel for some signals at light-panel circuits, a ribbon for the plain flags and a
  flat picture for the patterned ones. `lightpanels.lua` only tells the briefing which circuits have panels.
- The blue flag is plain, as Motorsport UK has it: our picture had the American yellow stripe. The Safety Car signal is
  a yellow flag and the "SC" board (NCR App.8 2.4).
- Seen in-game: all of them except plain blue, green and single yellow, which use the same code as red.
- **Cool-down lap, what AC allows (measured in-game):** `ac.tryToSkipSession()` returns false in a race, on track and in
  the box, so a race made longer than ours can't be ended on request. Once AC has the player down as finished it takes
  the car to its box again every ~0.15 s if it is put back on track. The way left is a longer AC race whose end race
  control never needs.
- Tests: 536 unit, 200 simulator (199 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-29 | v1.0.2: no more strobing at the end of a race, and the HUD in its own font

- **The end of a race (Saad):** the screen strobed and the car stood on its brakes on the track until the last car was
  home. 5 s after the player's flag AC fades out and sends the car to its box; race control's pit-teleport block refused
  it, so AC tried again every frame. The block now ends when the player takes the flag. Measured in-game with one car
  left crawling: the player is in the box after about 5 s and the screen fades once.
- **There is no cool-down lap for the player.** AC takes the car 5 s after the flag and nothing in CSP turns that off. REGS
  2.8 wants one: it needs AC's race to run longer than ours, with race control calling the flag. Not started.
- **The HUD's font:** Barlow Condensed never loaded. `"Barlow Condensed:fonts/..."` isn't found and CSP falls back to Segoe
  UI without a word; the file's path on its own works. Texts that were cut off or squashed now fit.
- **Messages:** AC's grey bar no longer covers our flags; it is used only when the Messages panel can't show (Race mode, or
  the window is closed). Rule references stay in the log, the reports and penalty decisions. The AI fuel and pit
  diagnostics go to the log only.
- The black, black/white and mechanical flags have an edge, so they show on the dark panel.
- A Safety Car called on the last lap that hasn't left the pit lane when the winner takes the flag is stood down; it used
  to go out after the results. Covered by the staging test, not yet seen in-game.
- Open: "HUD error: a" has been logged once as a race loaded (2026-12-23) and in none of the launches since.
- Tests: 540 unit, 186 simulator (185 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-29 | v1.0.1: where the MX-5 comes from, and a quick start

- The MX-5 was described as Saad's own work throughout. It is based on an older mod, the MaX5 Cup NA, whose owner has
  said Saad may share the modified car on any site, with no conditions (Saad, 2026-12-29). `docs/CONTENT.md`, the car's
  readme and its in-game description now say so. Car zip v0.1.1: those two files changed, nothing else.
- README: a quick start at Silverstone International, which comes with Assetto Corsa, so no track download is needed.
  **Not yet:** followed from start to finish on a clean install.
- No change to race control's behaviour. Tests: 540 unit, 184 simulator (183 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v1.0.0

- The same code as v0.6.26 with the version, README and docs brought up to date. Saad chose to release without the race
  weekend first: bugs are fixed as they turn up.
- The release carries three zips: race control, the MX-5 (0.1, unchanged) and the Jaguar Safety Car (0.7.0).
- **Not tested when it was released:** a race weekend driven by a person; the Safety Car anywhere but Silverstone
  International; the second part of a stopped race (Case B) launched from Content Manager; a person being waved by.
- **Known limit:** after a session restart an AI car that was in its pit box can get stuck by the pit wall.
- Tests: 540 unit, 184 simulator (183 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.26: AC's "Session Over" no longer covers our FINISHED banner

- `hideSessionOver` blocks that one AC message (`ac.blockSystemMessages`) while race control runs the session, and
  gives it back when race control is off. Online races are left alone.
- **Seen in-game** with the same block in a temporary app (a one-minute race at Silverstone International): Saad saw
  the finish without the text, and AC went on to its results. **Not yet:** from race control's own code, or launched
  from Content Manager.
- Content Manager's "Race cancelled" is not our bug: it shows when AC closes without a result (`Result: <NULL>` in its
  log). Oulton and Silverstone were closed by hand; Donington was before v0.6.15. All three events left through AC's
  results screen since then were scored. Leave with the X on the results screen, never Alt+F4.
- Tests: 540 unit, 184 simulator (183 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.25: the Safety Car's light bar flashes

- `lightbar.lua` lights the Jaguar's eight roof lenses (meshes `SC_LIGHT_01`..`08`) on any car, AI included: flashing
  from the order (NCR App.8 2.2, 2.3), dark from "lights off" (2.10). One half and then the other, a double flash each;
  the pattern and colour are OURS. A car without the lenses keeps the old tint (`ac.highlightCar`).
- In AC, more green than about a seventh of the red turns a lit amber lens yellow.
- **Seen in-game** at Silverstone International with the AI driving the Jaguar: flashing on the call, dark at lights off.
  **Not yet:** other circuits, dusk, and a replay (the lights aren't replayed).
- The Jaguar itself (separate download, not in this repo): amber lenses, stiffer suspension (3.66 deg/g of roll, 1.60 of
  dive, measured) and a refitted driver. Saad: it still sways when driven, which is fine, as it only has to look calm
  from outside. Left: packaging.
- Open: one "HUD error: a" logged as a race loaded with AC in the background; not seen again after a reload.
- Tests: 540 unit, 181 simulator (180 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.24: the Jaguar has an engine sound

- `carsound.lua` plays the Safety Car's engine at the car: nine loops from its own folder
  (`content/cars/brscc_jaguar_xf_sportbrake_sc/rc_sound/`), crossfaded and pitched to its engine speed, quieter from
  inside. No FMOD bank is needed. Without the car or its files nothing changes. Levels and distances are OURS.
- The loops come from TheLittleCrow's CC0 recordings of a 2019 Mini Cooper S (also a 2.0 turbo four), credited in the
  car's `CREDITS.txt`. They ship with the car, never in this repo.
- CSP trap: a new `ac.AudioEvent` says `isPlaying()` before it has ever been started. The loops are started once and only
  their volume changes.
- **Seen in-game:** Saad drove the car at Spa and approved the sound; a recording matched the loops. The Jaguar also
  waited, joined and led as the Safety Car at Silverstone International (v0.6.23 code). **Not yet:** the sound on the
  AI-driven Safety Car, from another car, or in a replay.
- Tests: 534 unit, 181 simulator (180 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.23: wave-bys, red flags and restarts, tested in-game

Six scripted races at Silverstone International (test driver on), each fault below seen in-game first.

- **Wave-bys (NCR App.8 2.7):** on a straight only (`waveStraights`, `waveBendDeg`, OURS), from right behind the Safety
  Car, once a car per period; the Safety Car slows and keeps to the other side while a car goes by (`waveSideOffset`).
- **Red flag (REGS 2.6.1):** the field drives back to the grid. From lap 2 it was put there the moment the red came out:
  any earlier crossing of the line counted. A car is back once it's slowed and near the line (`gridZoneM`, OURS). The
  marshals don't recover cars waiting there.
- **Case B restart:** the player's car is always in it, at the back and still out if it was out. Without it AC put a
  stranger in the player's seat and the Safety Car fell off the grid.
- **Stray pit stops after a session restart:** AC decides on a stop from the 1 litre it starts a timed race with, once it
  knows the car's fuel use. Race control now withdraws it every second unless it ordered the stop itself.
- **Joining the queue:** cars ease off from about 400 m (`approachMs2`, OURS) instead of 60 m. A stopped car is driven
  round (`R.goRound`, OURS), not followed.
- **Known limit:** an AI car that was in its pit box (recovered, or black-flagged) gets stuck by the pit wall if the
  session is then restarted from AC's menu, or by a Case A red flag. Clearing its orders, its grid slot and placing it
  without the teleport didn't help. Launching the race again is fine.
- **Not yet in-game:** part 2 of a Case B restart (AC only relaunches itself when Content Manager started it), a player
  who is waved by, other circuits. The test driver, waved by, hit the Safety Car: AC's autopilot takes no speed or line
  orders, so that says nothing about an AI car.
- Tests: 529 unit, 181 simulator (180 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.22: the Safety Car works in timed races

The first Safety Car periods since races became timed (Silverstone, test driver on). It had never been needed in the
20-race season, and could not have come out: it was stuck in its pit box.

- **It waits in the pit exit road** (NCR App.8 2.2; `pitexit.lua`, `R.sc.exitM`, `exitAcross`, OURS), off the circuit
  and facing the way it will go; the place is found from the track's own AI paths. It does its lap behind the field,
  then is placed there. It never uses its box: AC pins a car there and sends it out with 1 litre in a timed race.
  Without usable paths it falls back to the old way.
- **It joins on the order, wherever the leader is** (2.3), giving way only to a car passing the pit exit
  (`joinClearM`, `joinAheadM`, OURS). An earlier draft of this version waited for the leader: against 2.3, removed.
- **It keeps to its line.** The earlier drafts parked it backwards on the edge of the live track, so it turned round
  through the run-off to get going, and they moved it aside for wave-bys. `physics.setCarPosition` takes the
  direction of the car's *tail*: also corrected in the red flag's re-grid and the contact test.
- **Waved cars (2.7)** go round it on the other side at reduced speed, once it is up to speed (`joinedKmh`), and never
  with the incident just ahead (`waveIncidentM`, OURS). The leader is no longer waved past, with everyone after him, as
  he crosses the line (AC resets his position just before his lap count: `neutral.lua`, `M.leader`).
- **It stays out until most of the field has lined up** (NCR App.8 2.9; `R.sc.linedUpShare`, `linedUpGapM`, OURS), slower
  until then (`gatherKmh`), and for four laps at most. It was one lap whatever the field was doing.
- **Lights off are counted from the pit entry** (2.10), not the finish line. At Silverstone the pit lane starts 660 m
  before the line, so it missed it and led the field for another lap under green. **No green while it's on the track.**
- The 5-car-lengths warning (2.6) is only for cars that have joined the queue behind it; cars being waved past aren't
  judged on how they rejoin.
- **Leaderboard gaps:** right when AC freezes at the start (the first look at the grid can come late), never negative.
- **After a session restart** nothing race control ordered in the session before lives on (`AI.freshStart`). Cars were
  heading for the pits with no reason. A recovered or black-flagged car also stood on the next grid for good:
  `physics.setAINoInput` can't be undone in CSP 0.2.11, so cars are held on AC's braking counter now (`AI.hold`).
- **Seen in-game (Silverstone International):** a whole period: waiting in the exit road, joining on its line, the queue
  behind it, lights off, in before the green. **Not yet:** a session restart after a marshals' recovery with the new
  hold, wave-bys with the new rules, a red flag under the Safety Car, other circuits. The field also bunches hard into
  slow corners behind it: at Club cars touched and stopped.
- For testing: writing `meetings/autostart.json` before launching AC makes race control press Drive itself.
- Tests: 520 unit, 178 simulator (177 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.21: "forced off" has to mean it

- v0.6.19's new track-limits excuse was too generous: in the first eight minutes of Silverstone race 1 it excused 24
  excursions against 17 counted, for any car drifting over nearby in the last 2 s. It now takes a car about half a metre
  away, moving across, within 0.75 s (`R.conduct.excuseLat`, `excuseWithinS`, OURS). To check in-game.
- Tests: 490 unit, 177 simulator (176 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.20: the qualifying Leaderboard goes by valid laps

- Outside a race the Leaderboard, your place and your best lap now use the best valid lap, as the results do. AC's own
  best laps include the ones race control deleted, which gave gaps such as "+-6.477" and the wrong order (Silverstone).
  Display only; the results were right. Still to see in-game.
- Tests: 488 unit, 177 simulator (176 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-23 | v0.6.19: track limits judged by situation; one incident, one penalty

- **Saad's decision:** limit what the app learns about track limits, make it depend on the situation, as the default,
  and let people change it. Settings > Rules > Track limits: **by situation** (default), **lenient** (the old rule) or
  **strict** (no allowance).
- **By situation** (`tlzones.lua`, `R.tlUse`, OURS): the app counts how often, and how many wheels, the **AI** cars run
  wide in each 25 m of the lap. Only where at least 4% of passes do is it the mod's own line, only that far out, and
  never on more than 20% of the lap. Going wider there is a breach. Old passes fade, so a spot can be unlearnt. The
  player's car teaches it nothing. The old rule had learnt 40% of Cadwell for good.
- The numbers come from replaying the test season's excursions: a stricter share black-flagged most of the field at
  Cadwell and Oulton, because AC's AI doesn't tidy up after a warning. Six circuits ship with that data
  (`data/tracks/<id>_use.json`); a new one is learnt in about a lap and a half of a full field, not judged until then.
- **Forced off by a car moving across** now counts as a justifiable reason (App.7 1.6), without needing contact.
- **One incident, one penalty:** a car that forces another off by hitting it is judged once, with the contact
  (Anglesey race 2: +5 s twice for the same thing).
- Checked in-game: v0.6.16's give-back under yellow. Three cars at Anglesey gave places back within about 4 s.
- **v1.0.0 (Saad, 2026-12-23):** the automated season of 2026-12-22 is the full-season test. Saad will drive a race
  weekend at most, not a season.
- Tests: 488 unit, 176 simulator (175 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.18: the leaderboard gaps when the grid straddles the line

- Anglesey: the front row grids just past the start line, the rest behind it. AC doesn't count the first crossing, so
  the gap timer (`gaps.lua`) had the two groups a lap apart: +140 s, or no gap, for cars half a second apart. Display
  only; positions, results and penalties were right.
- Still to see in-game: Silverstone's leaderboard gaps with this version.
- Tests: 472 unit, 173 simulator (172 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.17: braking early for a hairpin is no brake test

- Cadwell race 3: a car got +10 s for braking a few metres early for the hairpin where the whole field slows to 30 km/h.
  Braking is now compared with the car's slowest normal speed over the next 60 m (`R.conduct.brakeTestCornerM`, OURS).
- **Checked in-game:** v0.6.15's fix for AC's stuck end-of-session fade. After Cadwell race 3 AC reached its results
  screen and closed normally.
- Tests: 470 unit, 173 simulator (172 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.16: giving a place back under yellow no longer locks up

- **Deadlock (Cadwell race 1):** the test driver passed a car under yellow and slowed to give the place back. At 30 km/h
  it counted as a hazard itself, so the yellow went with it, and the other car isn't allowed to pass under yellow: the
  two crept round for most of a lap with the lapping cars stuck behind. Now the car giving back stays above 50 km/h
  (`R.aiYellow.giveBackMinKmh`), keeps to one side while the other is within 60 m, and the other car isn't held behind
  it. Within 150 m of the stopped car both are still held to 50, so it's done once they're clear of it. All OURS.
- **Brake tests:** braking for a car within 80 m ahead that is no faster, on whatever lap, isn't one (a car lapping
  that queue got +10 s). OURS.
- Tests: 469 unit, 173 simulator (172 with OLD_CSP=1; the deadlock is recreated in it), broadcast and staging pass.

### 2026-12-22 | v0.6.15: AC gets its cars back once the results are recorded

- After Oulton's and Croft's last race AC's "session over" screen faded in and out for good and never reached its
  results (Snetterton and Donington were fine). Race control now drops its pit-teleport block and its hold on
  retirements once the session is recorded. **The cause is a guess:** check the end of the next events.
- **Seen in-game at Croft (v0.6.14):** the whole event, no false penalties, the AI in the pit lane after the flag, no
  penalties on the cool-down lap, and Content Manager's counter moved on.
- Tests: 468 unit, 170 simulator (169 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.14: passing after the flag means a full pass

- A pass after the chequered flag (REGS 2.8 II) is from a car length behind to a car length ahead (OURS). Side by side
  on the cool-down lap, two cars swapped the lead by centimetres and were both penalised (Donington).
- **Seen in-game at Donington (v0.6.13):** cars ran four wheels wide 21 times at the learnt spots in qualifying with no
  false "forced off" penalties; the whole event recorded; one season backup for it; AC's results screen came up by itself.
- Tests: 468 unit, 170 simulator (169 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.13: "off the track" means the same everywhere; CM kept in step

- **False "forced it off the track" penalties (Donington):** driving standards and contact used AC's own area
  (`wheelsOutside`), so a car using a wide exit counted as forced off by whoever was beside it. All four in qualifying
  were at spots the app had already learnt as racing line, and race 1 gave the test driver +35 s. Off now means all
  four wheels past the kerbs (`sn.off`), and never at a learnt spot (`tlzones.lua`), for forcing off, places gained off
  the track, unsafe rejoins and contact consequences. The one at Oulton was real (2.4 s on grass) and would stand.
- **Content Manager's round counter follows the season** (`CC.syncProgress`, champs.ini; shown after CM restarts). CM
  only counts a round left through AC's results screen, and can't know about one sat out. To check in-game: that CM,
  when it does count the round itself, doesn't count it twice.
- Tests: 463 unit, 170 simulator (169 with OLD_CSP=1), broadcast and staging pass. The off-track change has no test of
  its own; check it at Donington.

### 2026-12-22 | v0.6.12: the cool-down lap, and last-lap passes in timed races

- **After a race's flag the AI go to the pit lane** (REGS 2.8). After Oulton's last race they carried on round, crossed
  the line again and the whole field got +5 s and 3 penalty points each. An AI car is no longer penalised for that
  crossing: it goes where race control sends it. The player still is (REGS 2.4.3).
- **Timed races, corrected from v0.6.9** (`MT.timedResult`): everyone is still placed on the deciding lap, so
  penalties always count, but the cars AC lets do one more lap are placed by where that lap finished (OURS). v0.6.9
  ignored that lap, so a pass on it for the win didn't count. A car that retires on it isn't classified.
- A late penalty that records an event again makes no further season backup (one per event) and isn't announced again.
- Seen in-game: Escape on AC's "session over" screen after the last race left it fading in and out; not understood.
  Race control's own restarts and AC's results screen were fine.
- Tests: 459 unit, 170 simulator (169 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.11: AI cars can give a place back; no brake tests after qualifying's flag

- **Places gained off the track (App.7 1.7):** an AI car told to give one back had no way to, so it was always
  penalised a lap later. It now lifts while the other car is within `R.conduct.giveBackWithinM` (200 m, OURS). For
  every driver, the debt goes when the other car has pitted, retired or finished.
- **After qualifying's flag** a car is no longer judged on driving standards, as in a race. At Oulton a car slowing
  down just past the line got a 5-place grid penalty for a brake test.
- **Seen in-game at Oulton Park (v0.6.10):** no red flag after qualifying; grid penalties (3 and 5 places) applied to
  race 1's grid; race numbers steady; the track-limits ladder to +10 s; a yellow, a pass under it and the place given
  back; penalties for forcing off, a collision and an off-track advantage.
- To watch: Oulton has learnt eight "racing line" track-limit spots (`tlzones.lua`, OURS). If the AI cut more corners
  each season, the exemptions could grow until limits mean little there.
- Tests: 455 unit, 169 simulator (168 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.10: the last lap always counts

- Snetterton race 3 (test season): AC raised `isRaceFinished` for one car a frame before it counted its last lap.
  Race control recorded the finish on 6 laps instead of 7, then gave +5 s for crossing the line again. The finish now
  waits for that lap (`R.finishSettleS`, 1 s, OURS) and keeps the time of the flag.
- **Seen in-game:** the whole first event, and its hand-off to the season: standings, the season backup, the
  championship page, and Content Manager moving on to Oulton Park.
- Tests: 452 unit, 168 simulator (167 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.9: found running the first championship event in AC (Snetterton, test driver)

- **Seen working in-game:** a season started; its Content Manager championship (7 rounds); a round launched from CM ->
  qualifying -> race 1 -> race 2 with no input; grids from qualifying and race 1; points; the BMW staging; clean
  starts with no yellows on the grid (the v0.6.8 fix).
- **Timed races are decided on the leader's last completed lap** (`MT.decidingLap`, NCR Ch.12 App.9 1.12). AC flags
  every car the first time it crosses the line after the time is up, without waiting for the leader. A leader who
  crossed just before then did an extra lap (8 against 7), so no time penalty could have cost it the win.
- **Qualifying's flag:** a car that has taken it is finished, as in a race. Parked, it brought out a yellow and a red
  flag, which voided the laps of the cars still running. AI cars now go to the pit lane instead of lapping on and
  being reprimanded for crossing the line again (REGS 2.3.5).
- **Race numbers follow the driver** (season or meeting entry list, `RN.assign`). Cars without a painted number were
  numbered by grid slot, so the numbers changed hands every session.
- Timing: qualifying's session text no longer runs into the field size. A deleted lap no longer says "track limits #0".
  Race Control says that Content Manager must have started AC (CSP can't relaunch it otherwise).
- The test driver's laps are never valid (AC's autopilot), so it always qualifies last.
- Tests: 452 unit, 166 simulator (165 with OLD_CSP=1), broadcast and staging pass.

### 2026-12-22 | v0.6.8: audit fixes (season ban, grid yellows, retirements, second red flag)

- **A 12-point referral now costs one event.** It used to exclude the driver from every event left, and if that was
  the player the season could never move on. The points stay on the record; each further 12 is a new referral (OURS).
- **Sitting out a ban:** when the player is excluded, the Race Control window offers "Sit out this event: the others
  race it without you" (`SN.sitOut`). OURS: AC can't race without a player car, so the others score in championship
  order (average points per round), normal points, no fastest lap, no penalties. The rounds are marked `simulated`
  and tagged on the championship page. Content Manager's championship doesn't know the round was skipped: start the
  next event from the Race Control window at its circuit.
- **No incidents on the grid before the lights.** At Cadwell (2026-12-18) seven cars were called as stopped before
  the start, with yellows until 0:14 and a give-back order at 0:09. Hazards now start with the race. Likely trigger
  (not confirmed): AC showing the cars moving as it places them. A car stalled at the start is still caught.
- **Retirements go behind every car that took the flag**, last to retire first (Final Instructions 2024 s.12), in the
  results and the next grid. They were ordered by laps, so a retirement could start ahead of a lapped finisher.
- **A second Case B red flag** no longer wipes track-limits penalties from part 1.
- Tests: 445 unit, 163 simulator (162 with OLD_CSP=1), broadcast and staging pass. **To check in-game:** a clean start with
  no yellows, a grid after a race with a retirement, and a whole championship event (none has been run in AC yet).

### 2026-12-19 | v0.6.7: Broadcast A2 message bursts and spacing (Codex, reviewed by Claude)

- Practice HUD (OURS): driver notices replace the current text immediately and take priority over
  background updates for their eight seconds. A newer driver notice can replace an earlier one.
  Routine updates get 2.5 s of reading time before the latest pending item. Local yellow and clear
  notices supersede one another. All events still go to the log. Race mode and native messages are unchanged.
- Claude's review fix: news about other cars (an AI penalty, an incident) that arrives while a driver notice
  is up now waits in the pending slot and gets its own eight seconds once the notice ends, instead of
  never reaching the banner. A further driver notice keeps it waiting; it is dropped once over 16 s old.
  Queued routine news still only gets the rest of its eight seconds (about 5.5 s), which is fine.
- The banner stays open across changes. Long decisions share one text size across up to three rows.
  Timing reserves room for both digits during a position change. Leaderboard arrows have a separate margin.
- In AC, check a multi-car incident with the Messages panel open, including the return to green,
  P10 to P9 and back, and Reduce motion. Check the bundled fonts at 2240 x 1400 and your saved HUD scale.
  No change to saved window positions.
- LuaJIT on Windows: 426 unit checks, 159 simulator checks and 158 with OLD_CSP=1 passed.
  Broadcast transitions, bursts, layout and Safety Car staging passed. In-game verification is pending.

### 2026-12-17 | v0.6.6 | Versioning back to plain numbers; Claude is project lead

- **v0.6.6** is everything since 0.6.5: Codex's RC1 (results, red flags, SC staging), Broadcast A2, the
  Leaderboard, the SC choice, deploy-before-ready, the timed-race fuel fix and the Show everything button. The
  `-rcN` labels used along the way (rc1 to rc8) are retired.
- **Versioning (Saad, 2026-12-17):** plain `X.Y.Z`. Every shipped change bumps the patch number (0.6.7, 0.6.8 ...).
  No `-rc`, `-beta` or other suffixes. v1.0.0 is the release after Saad's full-season test.
- **Saad has made Claude project lead.** Codex works to Claude's briefs and doesn't introduce new conventions,
  schemes or process (see AGENTS.md).

### 2026-12-17 | v0.6.6-rc8 | "Show everything" back

- rc7 removed the developer "Show everything" button by mistake (Saad meant: switch off what it was showing on his
  screen, not delete it). Restored as in rc6. To get the normal view back after using it: untick Arrange panels and
  close the four menus; window positions stay where they are.

### 2026-12-17 | v0.6.6-rc6 | Show everything (developer view)

- Settings > Display > **"Show everything: open every window and arrange all apps (developer)"** turns on
  developer mode and sample content, opens every BRSCC window (the four menus too), puts our HUD panels in their A2
  spots, and 0.6 s later (once new windows have sized themselves) arranges **every other open app window**: Kunos,
  Python and CSP apps alike. Nothing is closed.
- `windowpack.lua` (pure, tested): menus are tiled in the centre area (`M.MENUS`), driving apps go round the edges,
  edges first, keeping the road area clear (`M.ROAD`), never overlapping (14 px gap, OURS: some Kunos apps draw
  outside their reported size). A full screen reports the windows it couldn't fit instead of dropping them.
- Seen in-game at 2240x1400: 9 BRSCC panels and 18 other windows, all placed with no overlaps.

### 2026-12-17 | v0.6.6-rc5 | Timed-race fuel, one-click HUD, clear road

- **Fuel (release blocker, seen in-game at Snetterton):** in a timed race AC starts the AI on about 1 L and reports
  `fuelPerLap` as 0 until a lap is done, so the top-up never ran and the whole field ran dry into the pit lane on
  lap 2. `ai.pitGuard` now uses a track-length estimate until AC's own figure arrives (`R.aiFallbackFuelLPerKm` =
  0.2, OURS, deliberately generous). Sim test 6c.
- **Settings > Display > "Open and arrange all BRSCC panels"** now opens every BRSCC HUD panel as well as placing
  it (`acc:setVisible`). The first-launch auto-layout still only places panels and never reopens one the driver
  closed. Seen working in-game.
- **Results only once your session is over** (you took the flag, the session ended, or it's recorded), in both
  modes. While you race, the Leaderboard has the live order and the middle of the road stays clear. Seen in-game.

### 2026-12-17 | v0.6.6-rc4 | Leaderboard window, Safety Car choice

- **BRSCC Leaderboard** (new window, `HP.leaderboard`, A2 style): the whole running order with car number, name,
  gap (race: interval to the car ahead; qualifying/practice: best lap, then the gap to the fastest), PIT and
  penalties (+N s, DSQ). A car that gains or loses a place slides to its new row over 0.45 s with a green or red
  arrow beside its position for 2.5 s. Reduce Motion snaps instead. Practice view only: Race mode hides it like
  Timing, because a BRSCC driver gets no live running order (the pit board does that job). It sits under the start
  lights on the left (`A2.layout`), and a big field shrinks to fit above Timing (`A2.leaderboardReserve`, OURS).
  Tests: `tests/broadcast.lua` (32-car fit at 16 screen/scale combinations, no overlap, the slide, the arrows,
  Reduce Motion).
- **Safety Car choice** (`sccar.lua`, Settings > Rules > Safety Car): Automatic (the XF if installed, else the BMW
  1M), the XF, or the BMW. A choice that isn't installed falls back to the BMW 1M, which ships with AC, so there is
  always a Safety Car and withdrawing the XF download never breaks a meeting. The XF's folder will be
  `brscc_jaguar_xf_sportbrake_sc`. Race control recognises the SC by its driver name, so any model works.
- UI coherence pass: all 13 windows use A2 (9 HUD panels via the A2 kit, 4 control windows via `A2.window` and
  `A2.section`). Nothing to change.
- Not yet seen in-game: the Leaderboard's slide and fit at 2240x1400, and an XF build (none exists yet).

### 2026-12-16 | v0.6.6-rc3 | Safety Car can be deployed before it's ready

- The lap-1 gap: the BMW does a staging lap before it's held in the pit lane, and until then a deploy was refused
  (Clerk button greyed out, auto-deploy waited). Now the Clerk or the auto-deploy can send it at any time (NCR
  App.8 2.3). The SC boards and the board-speed cap go out at once. The car joins from the pit lane once it's held
  there, by the usual wait for the leader. Its laps out (2.9, `R.sc.minLaps`) count from that release.
- It counts as "out" only after the release from the pit lane, never while it's still circulating behind the field
  on its staging lap. The same path covers a redeploy while it's still on its way back in after a green.
- OURS: the delay between the boards and the car is longer than at a real round (up to about a staging lap),
  because AC can't start it at pit exit. It's still a real car, not a virtual SC. Test: `tests/staging.lua`
  "deploy before ready". Not yet seen in-game.

### 2026-12-16 | v0.6.6-rc2 | Broadcast A2 across Race Control

- Eight driving panels and four control windows now share the A2 design. The meeting briefing
  and championship HTML include fonts for offline use. Window IDs stay the same.
- Practice puts position and intervals on the left and lap times and marshal posts on the right.
  Race keeps timing and messages out of the way until the appropriate boards or signals appear.
  The results panel waits for session results in Race mode. No changes to scoring or AI.
- OURS. The layout uses the smaller of the selected scale, logical width / 1440 and logical height / 740.
  Existing placements are preserved. Settings > Display > Apply Broadcast A2 layout explicitly moves
  the eight driving panels. Use it after a scale change. Arrange panels shows sample data.
- Before release, check the font loading, flag and ticker transitions, Reduce motion, pit board,
  results and saved window positions in AC. The RC1 Safety Car race test is still outstanding.

### 2026-12-16 | v0.6.6-rc1 | race decisions and first Broadcast panels

- Diagnostic exports leave the session running. Wait for investigations, count back Case C crossings,
  rebase Case B penalty deadlines and rescore late decisions from the pre-session points.
- Keep global instructions ahead of local indications. Protect pit exit and individual restart lines.
  Track yellow passes per opponent and separate successive track-limit excursions.
- OURS. The BMW waits six seconds and aims for a 60 m gap behind moving traffic on its initial pit trip.
  It still drives a staging lap. Early incidents, return and redeployment need a physical race test.
- Broadcast A2 flags and ticker are in place. LuaJIT passed 408 unit checks, 150 normal and 150 older-CSP
  simulation checks, plus staging and broadcast. Spa reached qualifying in AC. Race behaviour and HUD
  motion remain unverified in game. Historical entries below describe older builds.
**For:** the next Claude Code session on the user's Windows PC (desktop app, `windows-mcp` and `telemetrist` MCPs,
GitHub plugin and `gh` available).

**Read in this order:** `CLAUDE.md` (standing rules) -> this file (§1-§5, ~10 min) -> `docs/ROADMAP.md`. If a
`graphify-out/` folder exists, query it for code structure before reading source files. The rest of `docs/` is
reference: open it when the task needs it.

---

## 1. What we're building, and why
- A **CSP Lua app** for Assetto Corsa that runs offline races as realistic **BRSCC Mazda MX-5 Championship** rounds:
  marshal posts and flags, stewards and penalties, AI that obeys race control, full meetings and championships.
- **The user** is training for the real championship. **Realism outranks convenience in every decision.**
- **Sources of truth:** the 2026 BRSCC MX-5 Championship regs ("REGS", published 27 Mar 2026), the Motorsport UK
  NCR 2026, the BRSCC Driving Standards Policy 2026, and real BRSCC **Final Instructions** (Oulton Park 2024/2025,
  summarised in `docs/STEWARDING_V2.md` §0). Every rule value is in `src/brscc_race_control/rules.lua` with its
  article; values the rules leave open are marked **OURS**. **Never invent a rule.**
- **Same consequences for every driver**, the player included.
- **The user only drives.** Race control runs itself in every session. The Clerk of the Course window is a test
  and override tool only, and any use of it voids the session.
- Keep other series in mind (F1, F4, GT3, endurance): don't delete Code 60 / FCY or other infrastructure BRSCC
  doesn't use; BRSCC meetings just use the Safety Car.

## 2. Status
| Item | State |
|---|---|
| `main` | v1.0.5. CI runs all five suites + package |
| Last tag | v1.0.0 |
| Tests | Counts are in the newest entry above |
| Milestones | M1 to M6 built. A full season was run in AC on 2026-12-22 with the AI driving; in-game verification is partial |
| Branch | worktree `claude/mcp-access-check-f71546`; pushes go straight to `main` (`git push origin HEAD:main`) |

**Verified in-game (2026-11-30 / 12-01):**
- Standing start on AC's own grid start (boards follow AC's countdown, jump-start check, no false starts).
- Automatic Safety Car deploy from a stopped car; the SC's lap 1 behind the field and its own pit stop; red flag
  Case A (AC session restart); the race-long pit-teleport block (`blockTeleportingToPits` works on 0.2.11).
- Yellows at the right post, give-back under yellow, track-limits ladder, contact verdicts (v1), auto red flag,
  test scenarios, test meetings (qualifying -> race relaunch), the Clerk panel and the void.

**Built but NOT verified in-game (the v0.4.0 test plan covers them):**
- **Verified in-game 2026-12-01 18:00:** the Safety Car held 4.5 min in its box (not retired, with
  `physics.preventAIFromRetiring`), deployed, released to pick up the leader (249 m ahead), drove off (pit exit at
  15 s, 100 km/h), lights off, green, and back in the pit lane ready. Code 60 called from the Clerk window ran
  (countdown, on, prepare to go green, green), but every car got +10 s for speeding 2 s after it came on: fixed with
  a 6 s slow-down allowance (R.code60.slowDownS / R.fcy.slowDownS, OURS); re-check in-game.
  Second run (18:15): Code 60 errored every frame with a car stopped on track (`c60 and A or B` ran the FCY
  update on Code 60's state), so the AI was never capped: fixed. The test driver's AI level above 1 stalled the car
  on track: the pace setting is now 0.8-1.
  Third run (20:20, 15 laps): test driver at 1.00 with the field slowed went P10 -> P2 in 5 laps. Code 60: no
  errors, the AI capped at 60, but the whole field was still over 65 km/h 8 s after the board (AC's AI brakes
  gently): the AI is now capped from the 5-4-3-2-1 boards (R.code60.aiSlowBeforeS). Re-check in-game.
  Safety Car with an AI car stopped (scenario): deployed, marshals recovered the stopped car (REGS 2.4.2),
  SC released to the leader, lights off, green, re-held. BUT the scenario's car stops on the racing line: the
  field piled up behind it at The Link (a contact, +5 s), and three cars ended up in their pit boxes ("stuck in
  its pit box ... released") even with pit teleports blocked - not understood yet. Several AI cars got the
  "more than 5 car lengths" warning, some after lights off. Pit-lane speeding still untested.
- **v0.4.0 test run, 2026-12-01 20:45 (v0.3.4 + fixes in 0a4f582). NOT READY for v0.4.0.**
  Passed: standing start; Safety Car cycle (earlier run); marshal recovery; stewarding verdicts look sane;
  Clerk red flag + void carried over a Case A restart; test driver pace + field pace.
  Fixed after this run, sim-tested only (re-check in-game): Case A left the whole field frozen on the grid
  (gentle stops kept through AC's restart); a red flag didn't end Code 60; AC's own pit limiter is 80 km/h so
  every AI pit stop was "speeding" (AI now held to 57 in the pit lane, first 80 m after entry ignored); Code 60
  penalised two coasting AI (a car slowing >= 2 km/h/s now counts as complying); stuck AI retired into their boxes.
- **2026-12-09 (blind):** refactor - the race SC (1e), race red flag (1a) and session red flag (1h) moved verbatim
  into `rc_safetycar.lua` / `rc_redflag.lua` (`rcEnv()` passes G and helpers each frame); no behaviour change,
  every original line kept, suites green. M5 wired: `seasons/active.json`, "Start the 2026 season" / "Start
  championship event" in the Race Control window, meeting -> `SN.addMeeting` at the end of its last session,
  standings (+ Masters / Rookie, REGS 1.4.1 / 1.7.3; AI tags OURS by name hash, player's in Settings > Rules),
  tie-breaks (NCR Ch.4 App.3 Art.4). The meeting -> season hand-off is only unit-tested; check it in-game.
  NOTE: the app folder was missing on 2026-12-09: the user had disabled it in CM (apps/lua-off) for a non-BRSCC
  race. Reinstalled 2026-12-10.
- **2026-12-10 v0.5.1 (sim only):** Settings "Race control on" switch (off = a plain AC session from the next
  session start; "Restart session now" button). HUD polish the user picked (B + C): car-number plates (timing,
  results), a thin red rule under each title strip (OURS), gaps glide instead of jumping, new boards drop in with a
  flash, the SC board is now black SC on white (NCR App.8 2.4; Ch.10 App.2 3.5f - it was drawn yellow), a new
  "BRSCC Start lights" window (red lights on together and out together, NCR App.6 6.13-6.14a; boards above),
  a chequered finish card for 15 s, and a synthesised chime with race control messages to the player (Settings >
  Display > Sound). Track mods researched for the 6 missing calendar circuits (user to download).
- **2026-12-10 v0.5.2 (sim only): HUD motion.** One kit in `hud_common.lua` (UI clock, easing, change timers, panel
  fade, rolling numbers; Settings > Display > Reduce motion turns it all off). Flags: boards unfold with a slight
  overshoot, words follow, a flash, cleared signals fade out; flag images ripple like cloth ONLY where the NCR says
  the signal is waved (App.8 1.7: yellow, double yellow, green, waved blue / oil; red held steady per Ch.13 App.2
  4.18; black / BW / mechanical held; chequered waved = OURS). Start gantry: boards flip, reds come up together
  with a glow, lights out instant, GO pops. Strip: sectors fill on a change, yellows breathe. Messages: tag wipe,
  sweep, slide, fade-out. Timing: position / lap / times roll over, gained / lost arrow, new-lap glow. Pips flare,
  pit-board lines slot in, results cascade. Check in-game: smoothness at frame rate, nothing distracting.
- **2026-12-10 v0.5.3 (sim only): Championship window** (`script.rcChampionship`, WINDOW_11) + `season.lua`
  `held / standingsAfter / history / record`, per-event penalty points kept (`ppEvent`). FIXED: the 3 drops were
  applied from round 1, so early-season standings were only penalty points; mid-season now ranks by gross less
  penalty points x3, final by net (OURS: REGS 1.6.2 only defines the final score). Season JSON keys normalised
  to numbers on load.
- **2026-12-10 v0.5.4:** user saw v0.5.3 in-game ("looks good") and asked for every flag to move. Held signals
  (red, black, BW, mechanical, stationary blue / oil) now stir in a breeze (wave 0.25, slower; OURS); waved ones
  keep the full wave, so the two still read differently. Tagged v0.5.4. Launch AC detached (Win32_Process Create):
  a Start-Process child died when the user ended Claude's task.
- **2026-12-10 v0.5.5 (sim only):** every HUD panel fades in (0.25 s) and out (0.3 s, redrawing its last view)
  via `hudWindow`'s panelState; panel-level fades multiply. Settings > Display > "Preview every signal": 17 signals
  (flags, SC, Code 60, red, BW / mechanical / black, finish, the start boards and lights), 3 s each, display only.
- **2026-12-12 (CM integration, sim + in-game):** the season as a Content Manager championship (`cmchamp.lua`,
  `Documents/Assetto Corsa/champs/brscc_mx5_2026.champ`, written at season start and by "Update the Content Manager
  championship"). Format read from CM's source (gro-ove/actools) and seen working: track as `folder-layout`, weather
  = index into the SORTED weather folders, numbers not names (a wrong type -> CM saves defaults OVER the file); CM
  drops rounds whose track isn't installed. Seen in-game: CM launches a round as ONE AC launch; our relaunches are
  "the same game carrying on" for CM (no "Race finished" until AC finally closes). FIXED: `ac.restartAssettoCorsa`
  MERGES into race.ini, so CM's extra race session survived our qualifying relaunch; `restartWith` now writes the
  whole file first (`RI.replaceRun`, unit-tested; seen working on two relaunches). CM's round is a race-only
  "ticket": `cmRoundCheck` spots it (season running, next event's circuit, the season's drivers) and goes to our
  qualifying. CM points zero; official standings = ours + `championship.html` (`champpage.lua`). Championship
  sessions: R.championship (15 min / 10 laps, OURS). NOT DONE: the BRSCC Quick Drive (CSP new mode) - needs an
  in-game test of how our app knows it runs inside the mode (ac.store flag from mode.lua?).
  CM test run to the end 2026-12-12: CM scored the round only on the final exit, from our last race. FIXED the same
  day: finished cars parking on the cool-down lap were called as incidents (yellows at Abbey); snap.finished now
  makes detect.lua treat them like retired cars (OURS). AC came back on its setup screen after every relaunch.
  2026-12-13: race control now presses Drive itself after its own relaunches (meetings/autostart.json marker,
  ac.tryToStart while sim.isInMainMenu; seen in-game: "menu true, tryToStart -> true", straight into the car).
  Setting "Straight to the car" (Display, default on); a driver's own launch keeps the setup screen.
- **2026-12-13 light panels (v0.6.3):** `lightpanels.lua` + `H.lightPanel`. Calendar circuits carry
  `lightPanels` (Snetterton, Oulton, Donington, Croft, Silverstone yes; Cadwell, Anglesey flags only, unconfirmed).
  The flag station shows a flashing LED panel per signal, plus the marshal's yellow flag(s) at the incident post
  (NCR App.8 1.1, 1.6, 2.4); boards at the line stay boards. The Final Instructions say which applies. Not yet
  seen in-game.
- **2026-12-13 saved track-limit spots reload (in-game, Cadwell):** a fresh session logged "track-limit spots
  loaded: 9" at the first breach (shipped + saved files, duplicates dropped) and no strikes or new spots in the
  next two minutes at corners that had struck all session before.
- **2026-12-14 track limits (v0.6.5):** NCR App.7 1.6 "without a justifiable reason". An excursion within 2 s of
  being hit by another car, or with a hazard within 150 m ahead, is justified and not counted (D.justified, OURS);
  a spin of your own still counts (no exemption in App.7; 1.8 treats lack of control as reportable). One incident
  = one breach: no new breach within R.trackLimitIncidentS = 5 s (a spin crossing the line twice was 2-3 strikes).
- **2026-12-12 BRSCC Race Weekend mode (in-game):** `src/new-modes/brscc_weekend` (shipped to
  `extension/lua/new-modes/` by package.sh) shows in CM Quick Drive > More > Custom modes. BASE_MODE=RACE,
  PENALTIES=0, ALLOW_PHYSICS_ALTERATIONS=1 (race control needs the physics API), DISABLE_FLAGS=YELLOW, BLUE.
  mode.lua sets `ac.store('.brscc.mode', 'weekend')`; `modeWeekendCheck` starts a one-off meeting with CM's race
  laps and goes to qualifying. Seen working: meeting started, relaunched into qualifying, physics allowed, no errors.
  The chime's audio event loads (confirmed in the CSP log). The CM championship now has AC penalties off too.
- **2026-12-12 calendar tracks:** installed and mapped: Oulton Park `rt_oulton_park/international22` (34 pits; the
  current International without the second chicane, not "Hislops"), Croft `croft` (26 pits), Anglesey
  `angleseynew/angleseyinternational` (38 pits); Donington `doningtonpark2018/national` (Brun 2.02, 24 pits);
  Cadwell `cadwell_park/fullcircuit` (Terra21 1.3, 18 pits). Snetterton `snetterton2011/300` (Lasercutter and
  Rainmaker v2.0, 30 pits; two earlier downloads were GSC and Automobilista tracks: check for .kn5). All 7 mapped.
- **2026-12-13 v1.0 prep (sim only):** season file backed up on every save (seasons/history, newest 20) +
  "Restore the previous save"; season grid capped at the smallest calendar pit lane less the Safety Car (Cadwell 18 ->
  17, `SN.gridLimit`); Developer mode (off by default) hides Testing / AI / Marshal-posts tabs, the Clerk calls, test
  meetings and debug lines; flag panel steady width; Results lower in the default layout. BRSCC format from the series
  page: 20-min qualifying, 3 x 20-min TIMED races (Croft 2025 timetable agrees): meetings support raceMinutes
  (LAPS=0 + DURATION_MINUTES); red-flag progress is by time in a timed race (it was laps only: a timed race could
  never reach Case C); Case B restarts for the time left at the red (OURS). Oulton link = Reboot Team's MediaFire.
- **2026-12-05 NCR 2027 App.8 read (docs/NCR_RESEARCH.md 1a)** - 2.3 confirms release-at-once. Built (sim/unit only,
  NOT in-game): 2.7 a waved car goes round to the queue at R.sc.roundKmh (110, OURS) not catch-up pace; 2.8 an AI
  leaving the pit lane under the SC is held near the pit exit (setAIStopCounter, renewed) while the SC or a queue
  car is within 200 m before / 30 m past it, then goes round at roundKmh. The pit exit is learnt from the first
  car seen leaving the pit lane (G.pitExitSpline). In-game check: send a car into the pits under the SC.
- **2026-12-05 in-game:** `physics.setAICarPosition` on the SC at lap 0 (placed in its saved pit-lane spot):
  it got there but never moved again, even with awakeCar / setAIStopCounter(0) retries - same as teleportCarTo and
  setCarPosition. **The lap-1 drive-round stays**; experiment removed. SC lights (`ac.highlightCar`) seen in-game:
  amber glow on the BMW (chase camera). New Testing buttons: camera on the Safety Car / back on my car. Deploy
  only for a car stopped ON track was already the rule (detect.lua: off track = single yellow + marshals).
  NCR App.8 2.1-2.4 / 2.8 still unread: the ebook is now the 2027 edition and renders pages as images only.
- **2026-12-04 in-game (v0.4.1 + review fixes):** Safety Car: out at once, field queued tight behind it (map:
  cars 1-6 bunched), lights off, green, re-held; a few `5 car lengths` warnings while the queue formed; no
  errors. Not checked visually: the amber lights, lap-1 ghosting. Qualifying red (Clerk): red, laps under it
  deleted, AI sent in, green after ~80 s - but most AI never reached the pits in that time (60 km/h lap), so
  "held in the box, drives out at the green" is STILL UNTESTED. Fixed after: the session now resumes only once
  every running car is back in the pit lane (or after R.redFlag.sessionMaxRedS = 300 s, OURS). Test-driver was
  off (user had driven a track day): with it off, the player's car sits on the grid and is marshal-recovered.
  **Re-run after the fix: qualifying red VERIFIED** - red held ~3 min until every car was back in the pit lane
  (some needed a second lap to reach pit entry; laps under the red deleted), green, and the AI held in their
  boxes drove out again (most of the field back on track 30 s later).
- **2026-12-02 Safety Car review (Opus, read-only) -> fixes (blind, not in-game):** AI caution latched at 4 for
  the whole SC period (reset only when the cap is lifted, never under the SC) - fixed; leader pick counted cars in
  the pits / retired / the incident car and the queue lead could be the stopped car - fixed; a red flag left the
  wave-by side offsets on - fixed. New: queue controller `AI.queueCap` (SC speed fed forward + gap correction,
  target 10 m, off throttle under 4 m; R.sc.queue OURS) replacing the 140/match switch that concertinaed; SC grip
  1.0 (`setExtraAIGrip`; AC gives AI 120%) so it stops pulling away in corners; SC collisions off on lap 1
  (`disableCarCollisions`) until parked; flashing amber `ac.highlightCar` while the SC leads, off at lights-off.
  Review ideas not done: `physics.setAICarPosition` to skip the lap-1 drive-round (5-min experiment); deploy only
  for a car stopped ON the racing surface; NCR App.8 2.1-2.4 still unread (where the SC waits / joins); 2.8 pit
  exit under SC; a "puppet" SC (KN5 moved by script) - clashes with "no virtual SC", user's call.
- **2026-12-02 (blind, no in-game):** wave-by decisions moved to `NT.waveStep` (pure, unit-tested). Practice /
  qualifying red flag built (`sessionred.lua`): auto after a car is stopped on track 20 s or by the Clerk; AI
  pit and are held in their boxes with `setAIStopCounter` (as the SC); resume after 60 s red + 20 s clear unless
  under 2 min left (REGS 2.3.1); the lap a red fell in doesn't count. Marshal recovery now runs in every session
  (REGS 2.3.4: later qualifying laps not timed). Open question for the in-game run: whether AI held in their
  boxes drive out again at the green.
- **2026-12-01 23:10 Safety Car wave-by VERIFIED in-game:** the SC now leaves the moment it's called and any car
  between it and the leader is waved past (NCR App.8 2.7): `physics.setAISplineOffset` puts the SC on one side at
  70 km/h and the waved car on the other at 130, which then goes round to the back of the queue. Four cars were
  waved by; the queue ended leader first, waved cars at the back; lights off, green, SC re-held. The queue lead now
  closes at catch-up pace (capped at SC pace it never closed). The 5-car-length check judges a car only once it has
  lined up. The scenario car now steers to the edge while braking (not yet seen in-game).
- **2026-12-01 22:40 in-game:** the SC 5-car-length warnings came on the in-lap (lights off): the check now runs
  only while the SC leads (App.8 2.6; 2.11 lets the queue open up). NOT FIXED: the "Stop a car on track" scenario
  still stops mid-corner (Stowe) and four AI stop behind it; moving it to the edge once halted (setCarPosition)
  had no visible effect - the queue forms while it is still braking. Next idea: steer it to the edge as it slows
  (AI spline offset / setAIStopCounter-style pull-over) or stop it only on a straight.
- **Clean 8-lap race on v0.4.0, 2026-12-01 22:10:** start, SC lap-1 park, track-limits drive-throughs served,
  AI pit lane at 60 (no penalties), report written. Fixed after: four AI got +5 s for passing a car stopped after
  the flag (a finished car under R.cooldownStoppedKmh is no longer a car to stay behind). Test-driver only: my
  car ran the pit lane at AC's 80 (setAITopSpeed doesn't cap AC's autopilot) and stopped at Abbey after the flag.
- **Re-test 2026-12-01 21:30: Case A and Case B VERIFIED in-game.** Case A: AC restarted, the field drove off.
  Case B: race.ini rewritten (9 cars, marshal-recovered cars left out, 14 laps), AC quit (not CM-launched: start
  acs.exe by hand), part 2 picked up the ledger and the void, field raced from the grid. Code 60: AI capped, no
  AI penalties. Pit lane: an AI stop with no speeding penalty. Fixed after: the test driver now obeys caps like
  the AI (it collected +10 s x3 under Code 60); no second auto red flag while AC's Case A restart is pending.
  Not run: grid slot in test meetings (testing aid). Cars the marshals took out stay dead after a Case A
  restart (AC: teleported before completing a lap).
  **Case B redesigned:** AC is relaunched with race.ini set to the order one lap before
  the red (REGS 2.6.3, read from the published PDF) over the rest of the distance (OURS: the regs give no
  distance); marshal-recovered cars aren't restarted; cars not running at the red go to the back (OURS); the
  ledger and the void carry by driver name (caseb.json). Known gap: NCR App.6 9.1f (track-limit breaches on the
  rolled-back lap don't count) isn't applied. Old note:
  **Blocker: Case B restart deadlocks in-game.** Cars teleported to the grid and the parked field never drive
  off (AC behaviour, see section on AC). Needs a redesign: probably relaunch AC with a race.ini whose grid is
  the order one lap before the red and the remaining laps (as the meeting relaunch does), carrying part 1 for
  the aggregate (REGS 2.6.3).
  Open: the "Stop a car on track" scenario parks on the racing line (the field piles up); several AI got the
  5-car-length warning, some after lights off (check NCR App.8 2.10-2.11); grid slot in test meetings and the
  pit-lane green-flag-lap experiment not run (app windows stopped taking clicks).
- The SC queue (the AI sees the SC as the car ahead; only the car behind it at 100 km/h, the rest close up at
  140 km/h, 5 car lengths), SC pitting on its lights-off lap, racing from the line.
- Code 60 / FCY (wired 2026-12-01), the Clerk of the Course window, Case A void carry-over.
- Stewarding v2: contact judgement (responsibility, severity 0-4, sanctions per REGS 4.2.2, noted ->
  investigating -> decided) and the conduct offences (weaving, forcing off, unsafe rejoin, places gained off track,
  brake test, reversing, SC gap). All thresholds OURS and untuned.
- Offence penalties (pit speeding, ignored blues, cool-down passes, cross the line twice), marshal recovery = out
  of the race (REGS 2.4.2).

## 3. The user's machine and setup
- **Windows**, AC with **CSP 0.2.11** (build 3465). Exact paths are in the assistant's memory notes, not in the repo.
  The lua-sdk at `<AC>/extension/internal/lua-sdk` is the API source of truth; grep it before using any function.
  `docs/API_NOTES.md` has the verified list and AC behaviours.
- Content Manager is the renamed `AssettoCorsa.exe` in the AC root. **The meeting's relaunch only works when CM
  launched AC**; when AC was started directly (`acs.exe`), a relaunch just writes race.ini, so start `acs.exe` again.
- App installs to `<AC>/apps/lua/brscc_race_control/` (copy `src/brscc_race_control/*`, including manifest.ini).
  **Never copy files in mid-race**: CSP reloads the app and the session's ledger is lost.
- LuaJIT for the tests: add its `bin` to PATH in bash (see memory notes).
- `scripts/package.sh` finds python3 / python / py itself (the Windows Store `python3` stub is skipped).
- **Logs:** `Documents/Assetto Corsa/logs/custom_shaders_patch.log`, lines `BRSCC RC`. `tail -f` doesn't stream on
  this PC: poll with until-loops. Reports: `Documents/Assetto Corsa/brscc-race-control/reports/`; meetings:
  `.../meetings/` (`active.json` is the live one).
- **Screenshots:** windows-mcp `Screenshot` with `display: [0]` (dxcam); the first capture is often the Claude
  window: bring AC forward with `(New-Object -ComObject WScript.Shell).AppActivate(<acs pid>)` and click the AC
  taskbar icon.
- **Commits:** authored as the user through local git, **GPG-signed with the user's key** (if signing times out, the
  user has to unlock GPG; never type their passphrase). Co-author trailer from the harness. No model names in code.

## 4. Ground rules
- Talk casually, British English, as an equal co-worker. Challenge bad ideas. **Keep context lean** (read slices,
  grep, don't dump output).
- **Methodology (changed 2026-11-30):** rules, stewarding and HUD work go in chunks with unit + sim tests and one
  in-game pass at the end. **Anything that moves, holds or wakes cars** (teleports, gentle stop, AI caps, the SC,
  red flags, pits, starts) gets an **in-game smoke check as soon as it's written**. "Passes the sim" means the logic
  is right and AC's behaviour is still unknown: never call car-moving code done before seeing it in-game.
- Before every push: all three suites pass, VERSION bumped in manifest.ini and brscc_race_control.lua, package
  built (CLAUDE.md). Push and tag only when the user says.
- Desktop control only inside AC, CM, the terminal and our folders. Ask before changing CM/AC settings.
- Privacy: no usernames, personal paths or account details in commits.

## 5. Next jobs, in order (2026-12-13, towards v1.0)
1. **In-game circuit checks (test driver), 2026-12-13:** all six new circuits raced (3-lap MX-5 races): loads, auto
   posts with the tracks' own corner names, SC parks, no script errors. Track-limit spots learnt and shipped
   (`data/tracks/*_tl.json`): Snetterton 1, Oulton 4, Donington 3, Croft 1, Cadwell 9, Anglesey 4. Cadwell is the
   worst (361 excursions, 45 strikes before learning); Anglesey's AI went off after T3 once (reviews warned). NOT
   verified: a second session at a circuit actually starting with its saved spots (AC stopped taking the Drive click).
2. **Marshal posts per circuit:** real post positions and names (the auto posts already take corner names from each
   track's sections.ini where it has one).
3. **Unseen in-game:** a timed (20-min) race end to end incl. a red flag in a timed race (Case C by time); SC 2.7
   reduced speed and 2.8 pit-exit hold; pit-lane speeding; the chime being audible; the off switch; Developer mode.
4. **M6:** light panels, briefing sheets / Final Instructions per round, weather and time of day per round, a
   Championship window in the HUD's style, the empty "RACE CONTROL" box seen once at the start (unexplained).
5. **v1.0:** done, 2026-12-23.

## 6. Architecture
```
src/brscc_race_control/
  manifest.ini            10 windows (Settings, Race Control, 7 HUD panels, Clerk of the Course); UPDATE = rcUpdate
  brscc_race_control.lua  main: session state G, per-frame update, stewards' actions, meeting, report, windows
  rules.lua               every rule value + reference (pure data; OURS marks our choices)
  settings.lua            ac.storage settings (testDriver, neutralisation, scCarModel, hudMode, ...)
  compat.lua              compat.get (safe FFI read), compat.guard (error containment)
  -- pure logic (unit-tested) --
  sectors.lua autoposts.lua flags.lua detect.lua   marshal posts, flags, hazards, track-limit excursions
  yellowpass.lua         overtaking under yellow, give-back
  stewards.lua           penalise(), track-limits ladder, drive-through serve/convert, jump start, ledger
  contact.lua            stewarding v2 contact judgement: responsibility, severity 0-4, sanction table
  conduct.lua            stewarding v2 offences without contact (weaving, forcing off, rejoin, advantage, ...)
  standards.lua          BRSCC Driving Standards Policy (Yellow/Red Warnings)
  startproc.lua          board/lights sequence (AC countdown; red-flag restarts)
  blueflags.lua cooldown.lua redflag.lua neutral.lua   blue flags, after the flag, red flag cases, SC/Code60/FCY
  meeting.lua season.lua points.lua raceini.lua racenum.lua gaps.lua testscn.lua
  -- CSP-facing --
  ai.lua                 AI caps (yellow, pace, follow gap), pit requests, pit guard, parking
  hud_common.lua hud_panels.lua   AC-style panels, real flag images (flags/*.png)
tests/run.lua            unit tests      tests/sim.lua   the real app against a fake CSP API (OLD_CSP=1 for 0.2.11)
```

**Per-frame update order (main script `update`):** snapshot (the Safety Car is skipped and tracked as
`G.scIndex`) -> 1a red flag -> 1e Safety Car -> 1e2 Code 60 / FCY -> 1b standing start / 1b2 red-flag restart ->
1c blue flags + after the flag -> 1d pit speeding -> 1g marshals (pit-teleport block, recovery) -> scenario holds ->
1f contact incidents (noted / investigating / decided) -> 2 hazards and flags -> 3 per-car flag level, yellow passes
-> 3b conduct offences -> 4 per car: track limits, laps, cross-once, finish, AI pace (red, SC queue, Code 60/FCY,
cool-down, blue yield) -> trace -> report and meeting record.

## 7. AC behaviours learnt the hard way (also in `docs/API_NOTES.md`)
- A car **teleported before it has completed a lap loses its AI** for good (re-gridding, placing on track).
- AC's AI **won't drive up behind cars parked on the grid**; it stops behind them. A mid-race re-grid deadlocks.
  -> The green-flag lap was dropped; the start runs on AC's own grid start.
- AC **sweeps a stationary AI car into its pit box after ~20 s** and can retire it. `physics.blockTeleportingToPits`
  stops that (held race-long). The marshals recover a car stopped 60 s instead (REGS 2.4.2: out of the race).
- A car held with **AI no-input** never restarts; one held with a **gentle stop** gets swept. One held with
  `setAIStopCounter` drives off again, but AC retires a parked AI car after ~3 min unless
  `physics.preventAIFromRetiring(i)` is called continuously (it only lasts a while per call). AI pit stops are
  interrupted if the car is held in its box.
- CSP can raise **onSessionStart mid-race**; it's ignored once laps are on the board, except for our own Case A
  restart (`ac.tryToRestartSession`).
- AC counts the Safety Car in `racePosition` (P x/11).

## 8. Decisions log (approved by the user unless marked OURS)
| Decision | Reference |
|---|---|
| App-driven meeting: the app writes race.ini and relaunches AC between sessions | REGS 2.3.3 |
| UI: plain AC app style, real flag images (Wikimedia Commons), every panel movable | user, 2026-11-30 |
| Real Safety Car only, no virtual SC. Stand-in model `bmw_1m`; the real one is a Jaguar XF Sportbrake (user preparing the mod) | REGS 2.12 |
| Keep Code 60 / FCY for other series; BRSCC uses the SC | user |
| Standing start on AC's grid start, no green-flag lap (AC can't re-grid) | user, 2026-11-30 |
| Auto red flag: 3 cars stopped 30 s (OURS); one stopped car -> SC after 12 s (OURS) | REGS 2.6.1, App.8 Art.2 |
| Clerk calls and test scenarios void the session (no points, penalty points or warnings; not a round) | user |
| Track-limits ladder: warning, +5 s, +10 s, drive-through, DSQ | NCR App.7 1.11, FI 2024 §24.2 |
| Contact: responsibility + severity; race time penalties, qualifying grid penalties | REGS 4.2.2, App.7 1.5/1.8 |
| No lap-1 leniency; NFA / racing incident are normal outcomes | MSUK practice, decision sheets |
| Recovered car can't rejoin | REGS 2.3.4 / 2.4.2 |
| Offences with no set penalty: +5 s (OURS); Code 60/FCY speeding +10 s (OURS) | R.offences |
| 12 penalty points -> referral (excluded next round in-game) | NCR Ch.2 App.12 1.6 |
| Driving Standards: 2 contact penalties in a meeting = Yellow; contact DSQ = Red; Red = miss the next meeting (OURS) | DSP 2026 |

## 9. Open questions for the user
- Pit-lane start for a green-flag lap: does it work in AC? (in-game)
- Real Final Instructions for the 2026 rounds when available (Code 60 use, blend lines, briefing notes).
- The Jaguar XF Sportbrake Safety Car mod: swap `scCarModel` when ready.
- Calendar track mods (Snetterton, Oulton, Donington, Croft, Cadwell, Anglesey) for the season.
