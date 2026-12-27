<p align="center">
  <img src=".github/assets/hero.jpg" width="960" alt="Your room. Your arena. An iPhone showing a 2v2 match beside the sofa.">
</p>

<h1 align="center">ScanArena</h1>

<p align="center">
  Scan a room with your iPhone and play a 2v2 shooter in it, offline.
</p>

<p align="center">
  <a href="RUNNING.md"><img src=".github/assets/chips/platforms.svg" alt="iOS and macOS"></a>
  <a href="https://github.com/ertembiyik/ScanArena/actions/workflows/game.yml"><img src="https://github.com/ertembiyik/ScanArena/actions/workflows/game.yml/badge.svg?branch=main" alt="Game checks"></a>
  <a href="LICENSE"><img src=".github/assets/chips/license.svg" alt="Apache License 2.0"></a>
</p>

<p align="center">
  <a href="RUNNING.md">Running it locally</a> ·
  <a href="game/README.md">Controls and scanning</a> ·
  <a href="CONTRIBUTING.md">Contributing</a> ·
  <a href="PRIVACY.md">Privacy</a>
</p>

## Play a round

You're 17 cm tall. You can take cover behind a table leg, take the stairs up to the sofa or bounce off a trampoline
and land behind the other team.

One bot plays on your side and two play against you. First to ten wins, or whoever leads after 90 seconds.
Choose **Explore** to walk around on your own.

Open [game](game) in Godot 4.8 and press **F5** to play the villa. You only need a LiDAR iPhone to scan your own room.

<p align="center">
  <img src=".github/assets/villa.jpg" width="960" alt="The demo villa with a laptop and tennis racket on the sofa, a jump pad and miniature stairs.">
</p>

## How it works

Swift and ARKit capture the room. You can check the floor plan from above and rescan a missing patch before
saving. The phone keeps the [recording](PRIVACY.md) with the map.

Godot finds the connected floor, fits walls and furniture, then places the teams, supplies and routes up to high
surfaces. Open a saved room again and the current generator rebuilds it from the same scan.

It's a work in progress. Mirrors can create extra space, and furniture can merge if you only scan it from one side.
The game builds one floor at a time.

## Source

- [Game](game) for the match, bots, room generator and built-in villa.
- [Scanner](ios/Features/ScanCaptureKit) and [recording](ios/Core/Services/ScanRecordingKit) for the iPhone capture.
- [Bridge](ios/Game) for passing scans between Swift and Godot.
- [Character models](tools/hero-art/build_heroes.py) for the Blender source.

## License

[Apache 2.0](LICENSE). See [NOTICE](NOTICE.md) for the name, icon and third-party assets.
