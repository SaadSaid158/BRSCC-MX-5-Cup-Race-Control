# v1.0 test plan: one full season

The last check before v1.0: a whole 2026 season, raced as a driver. Each step says what to look for; note anything
off with roughly when it happened (the race report has the detail).

## Before you start
- [ ] Release zip and the car installed; all seven circuits installed (docs/CONTENT.md).
- [ ] BRSCC Settings: "Race control on" ticked, Developer mode off, test driver off.

## Season start
- [ ] Content Manager > Quick: a race at Silverstone International, the MX-5, 17 drivers or fewer.
- [ ] In-game, Race Control window: "Start the 2026 season". The message names the CM championship.
- [ ] Restart CM: Drive > Championships shows "BRSCC Mazda MX-5 Championship 2026" with seven rounds and the grid.

## Every round (launched from the CM championship)
- [ ] Race control takes the launch to qualifying (20 min), then three 20-minute races (two at Oulton Park).
- [ ] Each race's grid: qualifying for race 1, then the previous race's finish (REGS 2.3.3).
- [ ] Standing start: boards, the start-lights panel, lights out. No false jump starts.
- [ ] Flags at the right posts; yellows clear; no yellows for cars parking after the flag.
- [ ] Track limits: no strikes at corners the whole field takes (the learnt spots).
- [ ] Any incident: the Safety Car, if called, leaves the pit lane, collects the leader, and comes in cleanly.
- [ ] After the last race: CM marks the round done; the Championship window and the championship page update.

## Mid-season
- [ ] Penalty points carry between events; a driver at 12 is shown as excluded from the next event,
      and is back for the one after. If it's you: "Sit out this event" moves the season on.
- [ ] The Championship window: standings, round by round, your driver record, trophies.
- [ ] "Restore the previous save" works (try it once, then re-run the round if needed).

## Season end (Silverstone, the final)
- [ ] The final standings rank by net points (3 lowest dropped, REGS 1.6.2).
- [ ] Masters and Rookie trophy leaders shown.
- [ ] The championship page shows the full calendar with winners.

## Anything else
- [ ] One non-BRSCC session with "Race control on" unticked: no HUD, no stewards.
- [ ] HUD motion smooth; Reduce motion turns it off; the chime is audible.
