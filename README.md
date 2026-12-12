# Emberfall: Grand Forest RPG

A landscape fantasy RPG exploration prototype built with Godot 4.7 .NET (Mono), using GDScript and the Compatibility renderer for Android-friendly performance.

## Display and controls

The project uses a 1280 × 720 landscape canvas with expanded aspect handling. Different landscape ratios reveal more of the surrounding world without stretching its pixel art. Movement uses WASD or arrow keys, or the on-screen left stick. Hold Shift to run. Space or the on-screen sword attacks; E interacts with nearby chests. I opens inventory, P opens equipment, C opens crafting, and Escape opens the pause menu.

## World

The supplied 272 × 200 tile map replaces the earlier island. It has seven layered tile depths, roughly 6,800 placed details and actors, forest and coastal regions, highlands, lakes, roads, camps, ruins and outposts. Walkability, cliffs, plateaus, object footprints and climbable vines use the supplied masks and object coordinates. The player starts at Wayfarers' Camp. Camera easing respects the map edges.

Trees, bushes, creatures, NPCs, campfires and chests use the new handoff art. Creatures, the player and travelers use animated sprite sheets. The male/female character creator appears on first launch. The HUD uses the supplied portrait and health, mana and stamina bars; the atlas based inventory, equipment, crafting, shop, settings and pause screens are available in game.

## Android

An Android export preset is provided in `export_presets.cfg`. Configure the local Android SDK, Java SDK, and signing settings in Godot before exporting. Generated APK/AAB files are intentionally excluded from Git.

## Assets and data

The complete handoff is installed under `assets/`, `data/` and `scripts/`. It includes the tiled world map, masks, placed-object data, character animation definitions, UI atlas and screen layouts, item and recipe data, portraits, UI sheets, and their included license files. Legacy asset folders from the previous prototype have been removed. Craftpix license notes are kept alongside the assets they cover (`assets/LICENSE_*.txt`, `assets/ui/LICENSE_ui_pack.txt`); the repository's MIT license stays at the project root.

Open this folder in Godot .NET and run `scenes/main.tscn` to play.

## Testing

A headless smoke test boots the real game scene and asserts creature sprites, the character creator, save/load, equipment swapping, stack caps, crafting, shop, chest loot, combat, regeneration, hotbar clicks and every UI screen:

```
godot --headless --path . res://tests/smoke_test.tscn
```

It prints PASS/FAIL per check and exits with code 1 on any failure.

To eyeball every UI screen (needs a GPU or `xvfb-run` + Mesa), run `godot --path . res://tests/screenshots.tscn`; PNGs land in Godot's `user://` folder.

## UI layout notes

All panel geometry lives in `game.gd` (`_panel_rect`, `_compute_panel_scale`, `_compute_panel_origin`, `_to_local`) and is shared by drawing and click handling, so they cannot drift apart. Coordinates inside `_draw_*_contents` / `_press_*` are in panel units (the pixel grid of the source art). Several atlas values were wrong and have been corrected against the art: the craft close button is at x=120 (atlas said 183), and the panel titles, craft tabs, equipment ghost silhouettes and the CREATE button are baked into the sheets, so the code no longer draws them again.
