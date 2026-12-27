# ScanArena · Villa Rush

Open this directory in Godot 4.8 and run the main scene, or launch the Apple silicon Mac build. Blue plays against orange in an offline 2v2 match. First to ten points wins. At 90 seconds the higher score wins.

- Choose **Play** for a match or **Explore** to walk around without bots, a clock or scoring. Both options are also available on saved map previews. Use Pause → Main Menu to switch. On desktop, Enter starts a match and E starts Explore from the title.
- On touchscreens, drag on the left to move and on the right to aim. Tap the right side to level the view. Jump and Fire have separate controls. Hold Fire and drag to aim while firing. Open Pause and toggle **Auto Fire** to choose whether holding the crosshair on an opponent fires automatically. The trigger works in either mode.
- Tap the weapon name at the bottom to swap between rapid Pulse rounds (12 shots, one charge per hit) and longer-range Comet rounds (five shots, two charges per hit). Empty packs recharge independently. Tap the grenade icon to throw. The pink grenade bounces, bursts near an opponent or after a second, and recharges in seven seconds. Walls block the effect. It only affects the orange team.
- On desktop use WASD to move, mouse to look, Space to jump, left click to fire, F for fire mode, Q to change ammo, G for a grenade and Escape to pause.
- Follow the yellow stairs onto low furniture. Step into the centre of a round turquoise trampoline to launch in the direction of its arrows. Steer sideways in flight or let go for the guided landing. Jump from a sofa or bed for extra height. Jump just as you land for the strongest rebound. Explore starts facing a pad on scanned maps when a clear approach is available.
- Empty a rival’s four health bars to score a point. After three seconds without damage, you regain one bar, then another every 0.7 seconds until full. You can respawn as often as needed during a round. Each return takes 1.8 seconds and restores health and ammo. Your shield lasts 1.1 seconds or until you fire or throw a grenade.
- Aim at the head for one extra damage. Aim assist only pulls toward the body. Each knockout while alive refills the current weapon and restores one health bar. A finishing headshot or another knockout within six seconds cuts two seconds from the grenade timer.
- The close-range rival fires three Pulse rounds, then breaks for cover when hurt. Watch the other rival’s Comet barrel. A growing gold flash gives you time to duck behind furniture or dodge sideways before the shot.
- Look for supplies along side paths and on elevated surfaces. Run through a green kit for two health bars, yellow ammo to fill both weapons or a pink grenade to clear its cooldown after the previous one explodes. Supplies return after use. Rivals and teammates can take health kits too. Explore has no pickups.

## Play a new scan on iPhone

1. Choose **New Scan** and allow camera access. Sweep the floor, walls, doorways and furniture. Gold marks surfaces seen once. Follow the left or right hint and move sideways. Confirmed surfaces gain cartoon shading and mint highlights. A brief sweep and a tap mark new coverage. The small map and bar follow the current camera view, so a change in coverage at a doorway is normal. Only the overhead review shows the full scan. The live effect previews coverage and does not predict the final furniture models. Tap **Next** to check the map from above.
2. Yellow markers suggest possible gaps in the floor scan. Tap one or choose any spot on the map, then tap **Rescan Spot**. Follow the yellow dot on the small map to capture another angle and tap **Next** again. A scan without enough connected floor needs more coverage before play.
3. Choose **Save & Play** for a match or **Save & Explore** to try the jumps on your own. **My Maps** previews saved rooms and **Play** returns to your last selection. Spot repairs use the current AR session and are available only before saving. Start a new scan to replace a saved room. Discarding a draft keeps your earlier maps.

The game stores the mesh, available surface labels, colour samples, a cover and up to 48 small reference photos with camera poses locally. When a photo has a clear view, the game can use it for floor texture, furniture and lit screens. Furniture colours come from points near each measured surface. Photos add detail where the colours agree. Bed and kitchen fittings use the scan when enough measurements are available. The separate scanner app has its own storage.

New game scans save silent camera footage locally for map generation and debugging. Each tap on **Next** closes the current clip before review. Rescanning adds another numbered pair to the same map. **Discard** deletes the draft and its clips. Older maps still work without video.

- `camera-000.mov` contains the camera image in sensor orientation, with no game UI. HEVC targets 1920 × 1080 at up to 30 fps and about 45 MB per minute. Black bars preserve the full field of view.
- `camera-000.jsonl` has one record per encoded frame. Divide `tick` by 30 for playback seconds. `timestamp` is ARKit time in seconds. `transform` is the camera-to-world matrix in metres and `intrinsics` uses video pixel coordinates including padding. Both matrices are row-major. Skip records with `tracking` false for geometric comparisons.
- On iOS, reviewing a draft or opening a saved map analyses any uncached clips locally with Apple Vision. Each `camera-000.objects.json` stores camera poses, scene scores and available 64 × 48 instance masks with calibration and object scores from up to 180 tracked frames. The game skips further masks after 20 seconds and falls back to available data after 30 seconds. It can still read older `camera-000.vision.json` files.
- Under load the encoder can skip frames. Use timestamps to match footage. If recording fails or free space drops below 256 MiB, the game drops that pass’s video and tries to save a `camera-000.error.txt` diagnostic so the map can still be saved.

## Import on Mac

1. Capture a connected floor in the iPhone scanner. Cover the walking space on both sides of doors, scan furniture tops and move around each side where possible.
2. Copy the finished scan folder to the Mac. The game reads `mesh.bin` and optionally samples colours from the scanner's `points3D.ply`. If the folder contains video and pose records but no analysis, run `tools/analyze-scan "/path/to/scan"` from the repository root on a Mac with Xcode to create the same local cache. The game needs no network service.
3. Choose **Open scan folder** on the title screen or drop the folder or its `mesh.bin` onto the window. Choose **Play** when **My Home** appears. **Use demo villa** restores the bundled room. The import lasts for this session.

The importer aligns the mesh to its dominant wall directions and estimates one floor. It uses a 15 cm grid, the largest connected patch of floor and nearby surfaces. It closes large missing regions, builds solid boundaries and fits simplified cartoon furniture to measured heights and footprints. The same collision geometry drives floor navigation, spawn selection and route placement. Stairs need a clear approach and connected walking paths. Pads need a clear jump arc and landing. The generator skips unsuitable surfaces. A sparse scan can have no elevated routes.

For scanned rooms the game compares starting positions on the largest connected floor. It scores available space, overhead clearance, sightlines and the walking distance between teams. A meeting point along that path guides bot patrols, supply placement and the choice of furniture to climb. Small rooms and open spaces can leave fewer protected starts. The overhead fly-in marks your starting point before the clock runs. Tap to skip it. Explore and immediate rematches skip it automatically.

Reopening a saved room rebuilds it with the current generator and any cached video analysis. Surface colours come from samples near the measured height. Connected wall segments can extend into lighter wall evidence, and the game trims shallow overlaps with furniture. Light and shadow depend on the reconstructed windows, walls and furniture.

Room shape, window placement, colours and furniture types are estimates. Incomplete data, diagonal walls, mirrors or multiple floors can produce a poor map. The importer projects the coloured point cloud into each mask, keeps the closest point per pixel and matches the visible surface to the furniture. It refines dimensions and tints when at least two camera positions agree. Whole-frame scores and geometry remain available for surfaces without reliable masks. The importer requires repeated observations in the direction of a measured surface and rejects views blocked by fitted walls. It also checks for mirrored copies of seats and tables beyond a wall that the camera stayed on one side of. Symmetric furniture, incomplete coverage and angled mirrors can still confuse these checks. A failed import keeps the previous arena available.

## Bundled villa

The default demo uses 15 measurements from the villa scan and hand-modelled details based on local photographs. The ground floor spans about 13.45 × 3.79 metres. One game unit represents 10 cm, so a runner stands about 17 cm tall. The pool, courtyard and upper landing are scenery. The closed glass doors form solid boundaries. The game ships the measurements and stylised geometry. Private scans stay outside the export.

## Room lighting

Godot computes a small 3D texture of indirect light from room geometry, sunlight and lamps when a map loads. The floor and pool share one reflected camera. Desktop uses Forward+ with screen-space occlusion and indirect lighting. Mobile uses a narrower reflection buffer and skips both screen-space passes.

## Build and check

Run from the repository root with Godot on PATH. Use the matching export template for each platform. For iOS, [configure signing and run the export script](../RUNNING.md#scan-a-room-on-iphone) to include the native scanner in the generated Xcode project, then build the ScanArenaGame scheme for a device running iOS 26 or later. A plain Godot export omits the Swift scanner.

```sh
mkdir -p build
godot --headless --path game --import
godot --headless --path game --script check_reconstruction.gd
godot --headless --path game --fixed-fps 60 --script check_arcade.gd
godot --headless --path game --fixed-fps 60 --script check_duel.gd
godot --headless --path game --fixed-fps 60 --script check_recovery.gd
godot --headless --path game --fixed-fps 60 --script check_pickups.gd
godot --headless --path game --fixed-fps 60 --script check.gd
godot --headless --path game --fixed-fps 60 --script check_routes.gd
godot --path game --fixed-fps 60 --script check.gd
godot --headless --path game --export-release macOS
```

The reconstruction check covers overlapping furniture, visibility and mirror rejection. An optional scan argument exercises the specific two-pass regression recording with its cached observations. The arcade check covers Explore, touch controls, recharge, grenade scoring and bot visibility and memory. The headless match check plays a complete round. The graphical check saves stills in the build directory and advances the timer to test the results screen. The route check exercises player movement and bot navigation on the demo and a generated bedroom with a rotated mesh, a gap and a detached floor patch. It also checks recovery from an invalid mesh.

These optional commands use a local scan you supply. Only the original villa measurements will match the final diff. The layout check tests starting sightlines, overhead clearance, route distances and supplies on known regression scans. The route check expects both stairs and trampolines in this test scan and runs a match, replay and switch back to the demo. The last command checks only the demo's calibrated measurements.

```sh
scan="$PWD/scans/example"
godot --path game -- --scan "$scan"
godot --path game --fixed-fps 60 --script check_daylight.gd -- "$scan"
godot --headless --path game --fixed-fps 60 --script check_routes.gd -- "$scan"
godot --headless --path game --fixed-fps 60 --script check_maps.gd -- "$scan"
godot --headless --path game --fixed-fps 60 --script check_layout.gd -- "$scan"
godot --headless --no-header --path game --script bake_villa.gd -- "$scan/mesh.bin" | diff -u game/villa.txt -
```

The daylight check requires a graphics device. It compares frames across a small camera step at the villa threshold and at the first spawn of each supplied scan.

[Room assets](art/CREDITS.md) · [Godot Engine](https://godotengine.org/license/) · [Lilita One license](art/OFL.txt)
