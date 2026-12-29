# BRSCC MX-5 Cup Race Control

An Assetto Corsa app that runs offline races like a real **BRSCC Mazda MX-5 Championship** round:
- marshal flags;
- stewards and penalties;
- AI that obeys race control.

Every rule comes from the **2026 BRSCC MX-5 Championship regulations** and the **Motorsport UK National Competition Rules**, and the code says which article it implements.

I'm using it to train for a real MX-5 Cup season, so the aim is realism over convenience.

> **Status: v1.0.4.** A full 2026 season has been run in the game with the AI driving. No person has driven a whole race weekend on this version yet, so expect the odd bug and please [report it](../../issues/new/choose).

## Features
- **Marshal posts and flags:** posts are placed automatically from the track layout. A stopped car brings out yellow and double yellow; the track goes green after the incident; overtaking under yellow is penalised unless the place is given back.
- **AI that follows the rules:** the AI slows for yellows, doesn't overtake under them, serves its penalties, and doesn't pit unless race control sends it in.
- **Track limits:** checked per wheel against the surface underneath (kerbs are legal, grass isn't). The NCR penalty ladder applies: warning → +5 s → +10 s → drive-through → black flag.
- **Stewards:** incidents are noted, investigated and decided like real race control. Contact is judged on who was responsible (overlap, who moved across) and what it cost the other car, with penalties per the BRSCC regs (time penalties in races, grid penalties in qualifying). Weaving, forcing a car off, unsafe rejoins, places gained off the track, brake tests and reversing are judged too. Drive-throughs, penalty points, the 12-point referral and the BRSCC Driving Standards Policy (Yellow and Red Warnings) are in. The **same consequences apply to every driver**, you included.
- **Race procedures:** the standing start boards and lights, jump starts, blue flags, the cool-down lap back to the pits, pit-lane speeding, and the red flag (Case A, B and C).
- **A real Safety Car:** an actual car that comes out of the pit lane when a car stops on the track, leads the queue (no overtaking, close up within 5 car lengths), turns its lights off and pits, then green at the line. Code 60 and Full Course Yellow are there for events that use them.
- **Marshals:** a car stopped on the track is recovered after a minute and takes no further part (REGS 2.4.2).
- **Race meetings:** qualifying then three races (two at Oulton Park), with the grids set from qualifying and the previous race, grid penalties applied, and the same field of drivers all meeting. The app relaunches AC between sessions.
- **Results:** classification per the Motorsport UK rules (80% of the winner's laps, across the line within 4 minutes of the winner), championship points, and meeting standings, live in a results panel.
- **HUD:** nine movable panels in the Broadcast A2 style (flags, race-control messages, timing, the leaderboard, lap and sectors, track limits and penalties, pit board, start lights, results). The leaderboard's rows slide when a car gains or loses a place. Each car's real race number is read from its livery. *Practice* mode shows everything; *Race* mode is realistic: flags only at the post, boards at the line, a pit board once a lap.
- **Reports:** after each session you get provisional results, the race-control log, and evidence files.

## Install
1. You need Assetto Corsa, Content Manager and **Custom Shaders Patch** 0.2.11 or newer.
2. Download the latest install zip from [Actions](../../actions) (open the newest run and download *install-zip*) or from [Releases](../../releases).
3. Unzip it into your Assetto Corsa folder, the one containing `acs.exe`. It adds the app and the **BRSCC Race Weekend** mode (Content Manager > Drive > Quick > More).
4. The cars are attached to the [latest release](../../releases/latest): the Mazda MX-5 NA BRSCC 2026 Training, which you need, and the Jaguar Safety Car, which is optional. Unzip them into the same folder. Silverstone, the final round, comes with Assetto Corsa. The other six circuits are other people's mods: **[docs/CONTENT.md](docs/CONTENT.md)** lists each one, its authors and where to download it.
5. **Disable any other race-control or AI apps**, such as FIA-style race control apps. They fight over the AI and the flags.
6. Start any **offline** session. The app runs automatically. Its windows are in the CSP app bar on the right of the screen, all named **BRSCC …**.

## Quick start: your first race, no track downloads
Silverstone International comes with Assetto Corsa, so you can try everything there first.
1. Install the app and the MX-5 (above). The Jaguar Safety Car is optional.
2. In Content Manager, open **Drive > Quick**, then pick **BRSCC Race Weekend** under **More > Custom modes**.
3. Choose **Silverstone International**, the **Mazda MX-5 NA BRSCC 2026 Training**, and a field of the same car. Around 15 cars is a good start; use fewer on a slower PC.
4. Press **Go**. Race control runs qualifying and then the races, and relaunches Assetto Corsa between them. Don't go back to Content Manager in the middle.
5. After the chequered flag, slow down and drive back to the pits. The next race loads about a minute after you're in. Ignore the time on AC's own apps: it runs 15 minutes long so that AC doesn't take your car away (**Settings > Rules** turns the cool-down lap off).
6. After the last race, open the **BRSCC Race Control** window and press **Leave the track**.

Something wrong? [Report it](../../issues) with the track, the session and roughly when it happened, and attach the newest files from `Documents/Assetto Corsa/brscc-race-control/reports/`.

## Using it
**Panels.** Open the BRSCC windows you want from the CSP app bar. The app remembers your placements.
To use the Broadcast A2 positions, choose **Settings → Display → Apply Broadcast A2 layout**.
Reapply after changing HUD scale. **Arrange panels** shows sample content while you move the windows.
Untick it before you drive. **Preview every signal** cycles through flags, boards and start lights.

**Practice** shows position and gaps in Timing and your last and best times in Lap & sectors.
**Race** keeps the marshal signals, line boards and pit board, with results after the session.

**Safety Car.** *Settings → Rules → Safety Car* picks the car: **Automatic** uses the BRSCC Jaguar XF Sportbrake
when it's installed (a separate download on the release page) and the BMW 1M otherwise, which comes with Assetto Corsa, so there's
always a Safety Car.
Use **Reduce motion** for instant changes.

**A race meeting.**
1. Start any race at the track from Content Manager.
2. In the **BRSCC Race Control** window, under *BRSCC meeting*, set the qualifying length and the race laps, then press **Start meeting**. AC relaunches into qualifying.
3. After each session the same window offers **Continue to Race 1**, then Race 2 and Race 3. The app writes each grid and relaunches AC. Don't go back to Content Manager mid-meeting.
4. The **BRSCC Results** panel shows the session's result and the meeting standings.

**Test driver.** **Settings → Testing → Test driver** hands your car to the AI, for testing without driving. It's remembered until you untick it, and race control reminds you at the start of every session while it's on. Race control judges the car exactly as it judges you.

**Testing and the Clerk of the Course.** **Settings → Testing** has test scenarios (stop a car, stop your own car, slow car, contacts) and the **Race Control** window can start a short **test meeting** that never counts. The **BRSCC Clerk of the Course** window can deploy the Safety Car, call a red flag or Code 60 by hand. Both are for testing: any use **voids the session**, so its results, points and penalties don't count.

**Reports.** `Documents/Assetto Corsa/brscc-race-control/reports/` holds each session's results and log, plus evidence files. Meetings are saved in `brscc-race-control/meetings/`.

## How this was made
This project was **vibe coded**. I directed it and tested it in-game, and the code, research and tests were written by Claude (Anthropic's AI) in Claude Code. My part was the idea, the decisions and the testing; almost none of the code is hand-written.

The rule details all come from the official regulations: every value in [`rules.lua`](src/brscc_race_control/rules.lua) cites its source.

## Development
```bash
luajit tests/run.lua
```
```bash
luajit tests/sim.lua
```
```bash
OLD_CSP=1 luajit tests/sim.lua
```
```bash
scripts/package.sh
```
- `tests/run.lua`: unit tests for the rules.
- `tests/sim.lua`: an end-to-end simulated race against a fake CSP API.
- `OLD_CSP=1`: runs the same simulated race as if on an older CSP.
- `scripts/package.sh`: builds the install zip.

CI runs all of these on every push. [CHANGELOG.md](CHANGELOG.md) lists what changed in each version. The research notes and API notes are in [`docs/`](docs/).

## Disclaimer
This is an unofficial fan project, not affiliated with the BRSCC, Mazda or Motorsport UK.
