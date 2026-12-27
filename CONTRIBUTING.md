# Contributing

For a fix, include what went wrong and how to reproduce it. For a bigger change to scanning, gameplay or the
controls, open an issue first so we can talk through how it should feel.

- Run [the game checks](RUNNING.md#checks) from the repository root. Add a small regression case to the closest
  `game/check*.gd` script when you can.
- For room geometry, a few boxes with dimensions or a sketch of the floor plan help more than a description.
  Keep scans, videos, signing details and device IDs out of issues and commits.
- For Swift changes, use the versions in [ios/.mise.toml](ios/.mise.toml) and run `swiftformat --lint .` from
  `ios/`. For control changes, mention the device or input you tested.

Report [security or privacy issues](SECURITY.md) privately.
