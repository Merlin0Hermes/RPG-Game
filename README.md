# Emberfall: Island Roam

A landscape fantasy RPG exploration prototype built with Godot 4.7 .NET (Mono). Gameplay is implemented in GDScript and uses the Compatibility renderer for Android.

## Run

Open the project in Godot 4.7 .NET and run `scenes/main.tscn`. Move with WASD or arrow keys on desktop, or drag the left touch stick on mobile. Press Space or tap the sword button to attack nearby goblins. Press E or tap near a chest to open it.

## World

The game builds its 176 × 128 tile world from the Tiled map data in `data/world_map.tmj`, not from the preview image. The seven tile layers and placed props use the supplied tile atlas, object list, masks, and world metadata. Areas include Greyspire Highlands, Ember Mesa, Great Forest, Heartwater Lake and rivers, southern beaches, camps, ruins, caves, and outposts. Vines provide routes onto and down from plateaus.

The player, villagers, wildlife, and goblins use animated character sheets. Water, cliffs, plateau edges, vines, and prop footprints govern movement and collision. Chests remain open after interaction.

## Display

The project targets a 1280 × 720 landscape canvas. Expanded aspect handling adapts the camera and touch controls to different landscape ratios.

## Android

An Android export preset is provided in `export_presets.cfg`. Configure the local Android SDK, Java SDK, and signing settings in Godot before exporting. Generated APK/AAB files are intentionally excluded from Git.

## Assets

Source assets and the supplied Craftpix license notes are retained under `assets/`. The repository's MIT license remains at the project root.
