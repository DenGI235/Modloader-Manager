![Modloader Manager: a mod menu for GTA San Andreas](images/en/0_cover.png)

# Modloader Manager

An in-game mod menu for GTA San Andreas. It shows models, textures, pictures and sounds from the `modloader` folder and turns mods on and off without the ESC menu.

A MoonLoader script. It extends [ModLoader](https://github.com/thelink2012/modloader) and does not replace it.

[Русская версия](README.md)

![Rotating a model in the menu](images/en/rotate.gif)

## Features

- 3D model preview: rotation with the mouse, zoom with the wheel. The mod can stay off.
- Mods are turned on and off while the game is running. If a file needs a restart, the menu says so.
- Single models inside a pack can be picked: the rest stay in the folder but are not loaded.
- Crosshairs and fists from plain png, jpg and bmp pictures.
- Playback of wav sounds from a mod.
- Weapon mods for the local player only: other players keep the default weapons.
- Search, sorting, favorite weapons, priorities, renaming, and deleting mods to the Recycle Bin.
- Custom tabs, with mods dragged between them.
- Low-end PC mode: icons instead of models in the menu.
- Russian and English.

| | |
| --- | --- |
| ![Model preview with the mod off](images/en/1_preview.png) | ![The whole pack or a single skin](images/en/2_skins.png) |
| ![Crosshairs and fists from pictures](images/en/3_crosshairs.png) | ![Custom tabs](images/en/4_tabs.png) |
| ![Settings on one page](images/en/5_settings.png) | ![Sounds right in the menu](images/en/6_sounds.png) |

## Requirements

- GTA San Andreas 1.0 US (`gta_sa.exe`, 14,383,616 bytes).
- [ModLoader](https://github.com/thelink2012/modloader) 0.3.7.
- MoonLoader 0.26 with the [mimgui](https://github.com/THE-FYP/mimgui), `lfs` and `encoding` (with `iconv`) libraries in `moonloader\lib`.

Optional:

- SA-MP 0.3.7 and SAMPFUNCS: add the `/mods` command.
- CLEO 4.1.1.30f: lets `.cs` scripts from mods start without a restart.

## Installation

1. Download [ModloaderManager.zip](https://github.com/DenGI235/Modloader-Manager/releases/latest/download/ModloaderManager.zip).
2. Extract it into the game folder. `ModloaderManager.lua` must end up in the `moonloader` folder.
3. Check that `modloader\.data\config.ini` contains `AutoRefresh = true`. Otherwise changes apply only after a restart.
4. Start the game and press F9 or type `/mods` in the chat (the command needs SAMPFUNCS).

If the menu does not open, the reason is written to `moonloader\moonloader.log`, including any missing libraries.

The menu starts in Russian. The language button is on the settings page (gear icon, then the flag).

## Controls

| Action | How |
| --- | --- |
| Open or close the menu | F9 or the `/mods` command (the command needs SAMPFUNCS) |
| Turn a mod on or off | The switch on the card |
| Rotate the model | Drag with the mouse |
| Zoom | Mouse wheel |
| Reset the view | Double click on the model |
| Change the key or language | Settings, the gear button |
| Create a tab | Turn on developer mode in the settings, then press "+" |

Mods are stored in the `modloader` folder, each in its own folder.

## ModLoader issues fixed by the script

The fixes work only in the memory of the running game. ModLoader files are not changed. They are made for ModLoader 0.3.7 and GTA San Andreas 1.0 US: with another build, fixes that do not match are not applied.

**Bugs and crashes**

- Crash `0x7F39FB` when `hud.txd` was swapped while the game was running. ModLoader unloaded the HUD textures before the game released the radar icons. The order is corrected.
- Crash `0x7F0BF7` on tuned vehicles. If any mod contained an `.ide` file, refreshing mods erased the type of tuning parts. The type is now kept, and an already erased one is restored.
- Possible crash when `modloader.ini` changed. Two threads used the list of changed files without a lock. The lock is added.
- Crash or freeze of a second game window. The windows shared memory and a sound loading signal. Each window now has its own. The code of this fix is taken from the [ModLoaderMultiprocess](https://www.blast.hk/threads/257942/) plugin and adapted for Lua. Plugin author: [вайега52](https://www.blast.hk/members/460613/), many thanks! The script also works alongside the plugin. In addition, a similar shared disk reading signal in the game itself is fixed.
- Mods stopped updating after the Mod Loader page in the ESC menu was left without the Back button. Folder watching is started again on the next change made in the menu.

**Files that ModLoader did not update without a restart**

- Effects: `effects.fxp`, `effectsPC.txd`, `particle.txd`.
- `.ifp` animations, including `ped.ifp`.
- Vehicle textures: `vehicle.txd`.
- Grass: `plant1.txd` and the `grass` models.
- Small objects on the ground: `procobj.dat`.
- Objects that a mod adds to the map through a text `.ipl`.
- CLEO `.cs` scripts.

If a file cannot be updated while the game is running, the menu asks for a restart.

**Convenience and protection**

- The ModLoader delay before applying changes is reduced from 1 second to 0.03 seconds for changes made in the menu.
- ModLoader does not check mod files. The menu refuses to turn on a mod with empty or damaged `.dff` and `.txd` files.
- ModLoader cuts off file paths that are too long. The menu refuses to turn on such a mod and shows how many characters to remove from the folder names.

## When a restart is needed

- `.asi` plugins, `.cs3`, `.cs4` and `.cm` scripts.
- `ped.dat`, `statdisp.dat`, `furnitur.dat`.
- Mods that change original map lines in `.ipl` files instead of adding their own.
- Files that are in use by the game or failed the integrity check.
- A different version of the game, ModLoader or CLEO: the menu works, but some files update only after a restart.

## Where data is stored

- Enabled mods and priorities: `modloader\modloader.ini`. A copy made before the first change of each run: `moonloader\config\ModMenu\modloader.ini.bak`.
- Menu settings: `moonloader\config\ModMenu`.
- Chosen crosshair and fist: `ModMenu.pic` in the mod folder.
- Files of unchecked models get the `.off` ending.
- Deleted mods go to the Windows Recycle Bin. If the bin is off or the mod does not fit, nothing is deleted.

## Uninstallation

1. If some models in a mod are unchecked, check them again and apply. Otherwise their files keep the `.off` ending.
2. Close the game.
3. Delete `moonloader\ModloaderManager.lua` and the `moonloader\config\ModMenu` folder.

## Limitations

- Folders with letters outside the Windows code page are not listed. The skipped name is written to `moonloader.log`.
- A mod with `;` or `=` in its name cannot be given a priority.
- Scripts and plugins inside mods run with the same rights as the game. Only mods from trusted authors should be turned on.
- A second game window should be started after the first one has entered the game.

## Reporting a bug

Open an [Issue](../../issues) and attach:

- `moonloader\moonloader.log`;
- the crash text, if the game closed;
- the steps before the error;
- the versions of ModLoader, MoonLoader, SA-MP and CLEO.

---

Mods in the pictures are shown as examples. They are not included in the archive and belong to their authors.
