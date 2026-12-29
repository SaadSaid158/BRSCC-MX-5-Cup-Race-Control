# Content you need

BRSCC Race Control runs the 2026 BRSCC Mazda MX-5 Championship in Assetto Corsa. The app, the BRSCC Race Weekend
mode and the car come with each release. The circuits are other people's work: download them from the links below,
and thank the authors.

Install each track into `assettocorsa/content/tracks/`, keeping the folder name shown here: the calendar finds
each circuit by its folder and layout.

## Required

| What | Where | Notes |
|---|---|---|
| Content Manager | [acstuff.club/app](https://acstuff.club/app/) | Launches the championship and the BRSCC Race Weekend mode |
| Custom Shaders Patch (0.2.11 or newer) | [acstuff.club/patch](https://acstuff.club/patch/) | Race control is a CSP Lua app |

## The car

| What | Folder | Where |
|---|---|---|
| Mazda MX-5 NA BRSCC 2026 Training | `brscc_mazda_mx5_na_2026` | This project's release: `BRSCC-MX5-NA-2026-Training-car-*.zip`. Based on an older mod, the MaX5 Cup NA, shared with its owner's permission; the BRSCC physics are by Saad Said. Unzip into your Assetto Corsa folder |

Physics tuned towards the 2026 BRSCC specification: gear ratios, final drive, track widths and a Kumho HS52
shaved-tyre approximation (details in the car's `BRSCC_TRAINING_README.txt`).

The Safety Car is the Jaguar XF Sportbrake (`brscc_jaguar_xf_sportbrake_sc`) when it's installed: this project's
release, `BRSCC-Safety-Car-Jaguar-XF-v*.zip`. It is based on "Jaguar XF Wagon" by Nieve5677 (CC-BY-4.0), with engine
recordings by TheLittleCrow (CC0); see its `CREDITS.txt`. Without it, race control uses the BMW 1M (`bmw_1m`), which
comes with Assetto Corsa.

## The 2026 calendar

| Round | Circuit (layout) | Folder / layout | Mod and authors | Download |
|---|---|---|---|---|
| 1 | Snetterton 300 | `snetterton2011` / `300` | Snetterton 2011 v2.0, Lasercutter and Rainmaker, updated by DaBaeda | [Modland](https://www.modland.net/assetto-corsa-mods/tracks/snetterton.html) |
| 2 | Oulton Park International | `rt_oulton_park` / `international22` | Oulton Park 1.4, Reboot Team | [MediaFire (Reboot Team)](https://www.mediafire.com/file/1988gbrvaa7t6fk/rt_oulton_park.7z/), from their [GTPlanet release post](https://www.gtplanet.net/forum/threads/assetto-corsa-pc-mods-general-discussion.307899/post-13958415) |
| 3 | Donington Park National | `doningtonpark2018` / `national` | Donington Park 2.02, Brun | [Overtake.gg](https://overtake.gg/downloads/donington-park.3031/) |
| 4 | Croft | `croft` | Croft Circuit 1.0, Feels3, Terra21 and Jim Lloyd | [Modland](https://www.modland.net/assetto-corsa-mods/tracks/croft-circuit-2.html) |
| 5 | Cadwell Park | `cadwell_park` / `fullcircuit` | Cadwell Park 1.3, Jim Lloyd, Terra21 and Digga | [Modland](https://www.modland.net/assetto-corsa-mods/tracks/cadwell-park.html) |
| 6 | Anglesey International | `angleseynew` / `angleseyinternational` | Anglesey Circuit 2.0, Nukedrop | [Overtake.gg](https://overtake.gg/downloads/anglesey-circuit.9100) |
| 7 | Silverstone International (final) | `ks_silverstone` / `international` | Kunos | Comes with Assetto Corsa |

Snetterton: several Snetterton downloads are for other games (Game Stock Car Extreme, Automobilista). The right
one contains `.kn5` files and a `300` layout folder.

Pit boxes, which cap the grid size at each round: Snetterton 30, Oulton Park 34, Donington 24, Croft 26,
Cadwell Park 18, Anglesey 38.

## Broadcast typography

The app bundles [Barlow Condensed Bold](https://github.com/google/fonts/tree/main/ofl/barlowcondensed)
and [DM Mono Regular](https://github.com/google/fonts/tree/main/ofl/dmmono) under the SIL Open Font
License 1.1. Copyright notices and licences ship in `apps/lua/brscc_race_control/fonts/`.
The briefing and championship pages embed WOFF copies with their licence so they work offline.

## After installing

1. Start a race at Silverstone International with the MX-5 and the field you want for the whole season.
2. In the BRSCC Race Control window: "Start the 2026 season". The championship appears in Content Manager under
   Drive > Championships > BRSCC Mazda MX-5 Championship 2026 (restart CM to see it).
3. One-off meetings: Content Manager > Drive > Quick > More > BRSCC Race Weekend.
4. For non-BRSCC racing, untick "Enable Race Control for offline sessions" in BRSCC Settings.
