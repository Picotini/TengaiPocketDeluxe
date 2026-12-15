# TengaiPocketDeluxe

<p align="center">
  <img src="docs/platform_521x165.png" alt="TengaiPocket Deluxe - Psikyo 68k openFPGA Core" width="521">
</p>

Based on the [`Psikyo 68k openFPGA core by DanimanX v1.0.1`](https://github.com/DanimanX/TengaiPoketto), port of the **Psikyo 68k arcade system** (1993–1996) for the **Analogue Pocket**, based on [`ppriest/Arcade-Psikyo_MiSTer`](https://github.com/ppriest/Arcade-Psikyo_MiSTer). 

## Description

This fork aims to bring quality of life improvements to this core, especially for shmups. Differences with DanimanX v1.0.1 release :

**Controls :**
- clean inputs : Controls menu does not bug anymore (8 inputs max as defined in [`Analogue Keycode List`](https://www.analogue.co/developer/docs/openfpga/core-definition-files/input-json))
- new autofire input, adjustable via Autofire Frequency in core menu (Off / 15Hz / 20Hz / 30Hz)
- new default controls for Gunbird, Samurai Aces, Strikers 1945 and Tengai (A = autofire / B = bomb / L and R triggers = shot)
- direction inputs are rotated when Screen is rotated, but buttons inputs stay the same
- new input names for Battle K-Road (X = Light Punch / B = Medium Punch / A = Heavy Punch / Y = Light Kick / L = Medium Kick / R = Heavy Kick)

**Folders :**
- changed plateform's category to "Arcade Multi" since the core launches multiple games
- re-organised Assets folder with _alternatives\ folder where extra versions .json are located
- added support for Sengoku Ace (Japan, Set 1) sngkace.rom, Sengoku Ace (Japan, Set 2) sngkacea.rom and Samurai Aces (Korea) samuraiak.rom. Use python3 tools/build_rom.py -all to generate .rom from the zip
- added support for Strikers 1945 (Korea) s1945k.rom, Strikers 1945 (Japan, unprotected) s1945nj.rom and Strikers 1945 (World, unprotected) s1945n.rom. Use python3 tools/build_rom.py -all to generate .rom from the zip

**Appearance :**
- new icon conform to [`Analogue Pocket standards`](https://www.analogue.co/developer/docs/openfpga/packaging-a-core#graphical-asset-formats) (thanks to [`agg23 Image Processor`](https://github.com/agg23/Analogue-Pocket-Image-Process))
- new image core conform to [`Analogue Pocket standards`](https://www.analogue.co/developer/docs/openfpga/packaging-a-core#graphical-asset-formats) (thanks to [`agg23 Image Processor`](https://github.com/agg23/Analogue-Pocket-Image-Process))
- improved core description

**Display :**
- new Display Rotation menu for vertical games : Up 4:3 (Default), Up 6:5 (Larger), Up 8:7 (Larger+), 90 CW (Right) and 90 CCW (Left)
- new Display Rank menu : displays player's current rank level (Shot power only for now). Thanks to [`Barbudreadmon`](https://github.com/finalburnneo/FBNeo-cheats) for documenting cheatcodes for Samurai Aces, Gunbird and Strikers 1945 with memory codes in FBNeo-cheats
- new Display BGM Title menu : displays current music playing in game

**System :**
- entering Analogue Menu now pauses game and music
- re-arranged Core menu for maximum features and clarity
- new Freeplay mode (DIP SW 1 [1]~[8] are ON, like documented on the operator's manual for each game), doesn't work for Strikers 1945 (Documented on MAME Forums)
- new Bonus Life menu : 400k (Default) & 600k for Gunbird & Samurai Aces, 600k (Default) & 800k for Strikers 1945 & Tengai
- new Service Mode menu : Off (Default), Service Mode On and Debug Menu On. Set Service Mode to "Debug Menu On" and Reset Core to get the developers' test menu. The core holds P1 Button 1 for the first 4 seconds, which is how the games natively unlock it. Debug menus documented by [Kuze](https://www.arcade-projects.com/threads/psikyo-debug-mode-unlocks-gunbird-strikers-1945-tengai-samurai-aces-battle-k-road.22199/)


## To do

68k platform :
- make BGM text appear from Right
- implement Rank system memory reading for Tengai (most complex of the 4 games)
- implement Pink Bullets Cheat (radio box)
- implement Movement Boost Cheat (slider x1 x1,1 x1,2 x1,3 x1,4 x1,5 x1,6 x1,7 x1,8 x1,9 x2)
- implement Bullets Slowdown Cheat (slider x1 x0,9 x0,8 x0,7 x0,6 x0,5 x0,4 x0,3)
- implement Show Hitbox Cheat (radio box)
- implement Stage Select Cheat (from Debug menu)

Game specific :
- Battle K-Road : define Blood Effects : Off (Default) Handicap Mode : Off (Default) Demo Sounds : On (Default)
- Battle K-Road : verify correct implementation of Blood Effects (DIP SW 2-5 ON/OFF) and Handicap Mode (DIP SW 2-6 ON/OFF)
- Strikers 1945 : restore Pilot Reveal Endings for a less censored World version (to look like the Japanese one)
- Tengai : implement Unlock Hidden Character Cheat (Aine) (arcade cheat code : ↑↑↑ ↓↓↓ ↑↑↑↑↑↑↑ on the "?")

Git issues :
- clean icon implementation compilation (x2 operations ?)
- remove unnecessary files from git (banner.png, platform.bin & icon.bin...)
- inject version variable in code when compiling for automatic versionning

## Installing

1. Build the package with `python3 tools/package_pocket.py`, then extract `release/TengaiPocketDeluxe_v1.0.1.zip` to the root of the SD card.
2. Build the `.rom` files (below) and copy them to `Assets/psikyo/common/`.

## Building ROMs

```bash
python3 tools/build_rom.py --all upstream/Arcade-Psikyo_MiSTer/releases /path/to/mame/zips roms/
```

## License & Credits

Coded with Claude.ai Sonnet 5.5. Shout-out to DanimanX, Paul Priest, Tobias Gubener, Daniel Wallner, Jose Tejada and Sorgelig for their awesome work !

- Original port developed by **DanimanX**.
- Original Psikyo MiSTer core by **Paul Priest** ([Arcade-Psikyo_MiSTer](https://github.com/ppriest/Arcade-Psikyo_MiSTer)), vendored under `upstream/`.
- TG68K.C by **Tobias Gubener**, T80 by **Daniel Wallner**, jt10/jt49 by **Jose Tejada**, SDRAM controller by **Sorgelig**.
- openFPGA APF framework by **Analogue**.
- Licensed under the **GNU General Public License v3.0 (GPL-3.0)**.

Game ROMs are copyrighted and not included.
