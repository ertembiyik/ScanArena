# Running ScanArena

## Play the villa

Install the standard [Godot 4.8 editor](https://github.com/godotengine/godot/releases/tag/4.8-stable).
Import `game/project.godot` and press **F5**. The first import takes a little longer while Godot prepares the assets.

From the repository root, with `godot` on your path, the equivalent is

```sh
godot --headless --path game --import
godot --path game
```

Press **Enter** to play or **E** to explore. Move with **WASD**, aim with the mouse, click to fire and press
**Space** to jump. [All controls and map imports](game/README.md).

## Scan a room on iPhone

Use a Mac with Xcode 27, a LiDAR iPhone running iOS 26 or later and the matching Godot 4.8 iOS export templates.
Install the templates in **Editor → Manage Export Templates**. Sign in to Xcode and pair your phone.

Replace the team ID and bundle ID below with your own. The bundle ID determines which saved maps the app can see.

```sh
DEVELOPMENT_TEAM=YOURTEAMID GAME_BUNDLE_ID=com.example.scanarena tools/export-ios
open build/iphone/ScanArenaGame.xcodeproj
```

Select the **ScanArenaGame** scheme and your iPhone, then run. If Godot isn't on your path, set `GODOT` to the
editor executable. The export script adds the Swift scanner and Metal shaders. Run it again after changing the
game or scanner. The Xcode project in `build/` is generated.

For performance testing, run `tools/export-ios --release` with the same IDs and use the Release configuration in Xcode.

Choose **New Scan**. Start with the floor and move sideways around furniture. Tap **Next** to check the map from
above. Pick a gap and tap **Rescan Spot**, or choose **Save & Explore** to check the jumps. A saved map includes
[silent video of the room](PRIVACY.md).

## Checks

```sh
tools/check-game
```

This imports the game and runs the headless checks with the villa and synthetic rooms. The
[lighting and layout checks](game/README.md#build-and-check) need a graphics device or your own scan.

## Other tools

The Tuist workspace in [ios](ios) builds a separate scanner prototype. Its scans live in a different app container.
The game runs without Tuist, Blender or a training step.

- [Room comparison](tools/room-study) compares a reconstruction with frames withheld from a local recording.
- [train-scan](tools/train-scan) is an optional experiment for the standalone scanner. It needs a paired phone,
  `SCAN_DEVICE`, the scanner's `SCAN_BUNDLE` and a local [msplat](https://github.com/rayanht/msplat) build at
  `vendor/msplat/build/msplat`. It copies scans to your Mac and writes the trained splat back to the phone.
