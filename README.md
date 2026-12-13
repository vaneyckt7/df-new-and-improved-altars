# Improved Altars (rotate and assign color), a Dwarf Fortress mod (DFHack)

Give your gods an altar worth kneeling at. This DFHack mod for graphics mode gives you an altar that looks like an
actual altar, drawn to match the game's own style. From the altar's sheet you can turn a built altar sideways
(front view or turned view) and pick its cloth color from over 5000 shades with three sliders. No DFHack? Add the
mod when you create a new world and its altars still get the new art, facing front with the red cloth.

All of it is cosmetic: the game has no notion of an altar's facing or cloth, so nothing about the altar or its
temple changes. The save only gains a small DFHack note for each altar you turned or recolored.

![Altars in game](steam/preview.png)

## Install

Needs Dwarf Fortress 53.17 (Steam) with DFHack 53.17-r1, in graphics mode. It was tested only on the Steam
Windows build of the game running under Wine on macOS. Other versions and platforms are untested.

**From the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3855321038):** subscribe, then start the game through DFHack and load a fort. DFHack runs scripts
straight from the mod's `scripts_modinstalled/` folder, so it works in existing forts and does not have to be
added to a world.

**By hand:** copy `mod/` into the game's `mods/` folder (on Windows `%APPDATA%\Bay 12 Games\Dwarf Fortress\mods\`)
and name the copy `new_and_improved_altars`.

To uninstall, unsubscribe or delete that folder. The game keeps its own copy of mods, and DFHack runs the script
from that copy too, so also delete any folder whose name starts with `new_and_improved_altars` (the game adds the
version, as in `new_and_improved_altars (100)`) under `mods` and `data/installed_mods` in the game's data folder,
unless you still play a world generated with the mod in its mod list. The notes left in your saves do no harm.

## Use

Click a built altar. After its name on the sheet there are two small buttons:

- **Turn** (the round arrow) switches the altar between the front view, the default, and the turned view.
- **Cloth** (the small banner, drawn in the altar's cloth color) opens the "Altar cloth" window: Hue, Saturation
  and Brightness sliders, a "Default red" button and "Done". The altar changes as you set them. Click the banner
  again or "Done" to close the window. It does not pause the game.

Facings and cloths are saved with the fort. The altar's icons on its sheet show the new picture too.

Wherever the game draws an altar itself, the mod points the game's picture at its own front view with the red
cloth. That covers altars lying around or in stockpiles, item icons and the "Offering place" button of the build
menu.

The mod is two DFHack overlay widgets, both on by default:

- `improved-altars.map` draws the altars. `overlay disable improved-altars.map` gives every altar the game's own
  picture back until you enable it again.
- `improved-altars.sheet` holds the two buttons and swaps the sheet's icons. Don't move it: it is placed against
  the sheet's title.

From Lua (in the DFHack console, type `lua` first):

```lua
local altars = reqscript('improved-altars')
altars.set_facing(building_id, 1)   -- 0 front view (the default), 1 turned
altars.get_facing(building_id)
altars.set_cloth(building_id, n)    -- 0 the red (the default), 1 to 5184 a color from the sliders
altars.get_cloth(building_id)
```

## How it works

DFHack lets an overlay widget run after the game has drawn the map into layers of texture numbers and before
those layers reach the screen. The map widget puts the right texture in the cell of every built altar in view,
one for each material, facing and cloth. It paints each texture the first time it is needed, from
`template.lua`, with the shades the game keeps for the material's color, so every material gets its own altar
and there is no color table to maintain.

For the places the game draws by itself, the altar's item definition holds a list of pictures, one per kind of
altar shown. While the map widget is on, every entry points at the mod's front view in that color. The game's
numbers are put back when the widget is switched off or the world is unloaded. Nothing of this is saved.

Facings and cloths are stored per fort in DFHack site data under the key `improved-altars`, keyed by building
id, as `facing + 2 * cloth`. An altar you never touched is not stored.

**Worlds generated with the mod in their mod list:** `mod/graphics/` replaces the game's own altar picture with
the front view, so the game draws the new altar even without DFHack. Tried in a new world with the map widget
switched off: built altars in five stones and metals, an altar lying on the ground and the build menu's
button all showed the new altar. (A loose altar in a stockpile was seen with the widget on.) Like any graphics mod added at world generation, it ties that world to the mod.

## Limits

- Only built altars can be turned and recolored. Altars in stockpiles and the build menu always show the front
  view with the red cloth.
- Every color you try leaves one small texture (4 KB) in memory until the game is closed. The sliders have
  stops, so this stays bounded.
- A worn or decorated altar looks like any other.
- Switching all of DFHack's overlays off at once (`disable overlay`) is not noticed: altars in stockpiles keep
  the new picture until the world is unloaded.
- When an altar is taken apart, its few bytes in the save stay.
- Graphics mode only. The text (ASCII) mode is not supported.
- Not yet tried in game: an altar planned from the build menu. One planned by script showed no picture at all,
  with the widget on or off.

## Files

- `mod/` is the mod folder: `info.txt`, `scripts_modinstalled/improved-altars.lua` (the script),
  `scripts_modinstalled/internal/improved-altars/template.lua` (the art), `.../turn.png` (the turn button) and
  `graphics/` (the picture for new worlds).
- `test/` holds the tests: `lua test/run_tests.lua` (Lua 5.3 or later; DFHack and the game are stubbed).
- `steam/` holds the Workshop main picture, the gallery (`steam/gallery/`, uploaded in name order) and page text.
- `tools/` holds the release tools: `build_mod.py`, `upload_workshop.py` and its test `test_upload.py`.

## The art

The art lives in `template.lua` as text: two tiles, front view then turned view, each 32 rows of 32 characters.
Digits 0-8 are shades of the material's color, a-e the cloth from dark to light, `s` the half-clear drop shadow
and `.` nothing (see "the art" in the script). It was drawn with tools outside this repository. To change it,
edit `template.lua` and redraw `mod/graphics/images/improved_altars.png` to match. That file is the front view
painted with the colors in `test/palette.txt`, and `lua test/run_tests.lua dump` prints those pixels. The build
step refuses to run while the two differ.

## Making a release

1. Run `lua test/run_tests.lua` and `python3 tools/test_upload.py`.
2. In `mod/info.txt`, raise `NUMERIC_VERSION` and `DISPLAYED_VERSION` and write a `STEAM_CHANGELOG` line. DFHack
   uses the copy with the highest number.
3. `python3 tools/upload_workshop.py <libsteam_api library>` builds `dist/new_and_improved_altars/` (it runs the
   tests and the picture check first) and uploads it through the running Steam client. Any game's copy of
   `libsteam_api` will do. A new item is created private, and its number is written into `mod/info.txt`: commit
   that line, or the next upload makes a second item. Use `python3 tools/build_mod.py` alone to build without
   uploading. The page text is `steam/workshop_description.txt`.
4. The pictures are not part of that upload: run it again as
   `python3 tools/upload_workshop.py <libsteam_api library> dist/new_and_improved_altars images` to send
   `steam/preview.png` as the main picture and `steam/gallery/` as the gallery.
