# Offline room comparison

Run from the project root with a trusted local copy of a saved game scan, Godot 4.8 and uv. Keep the output private. The atlas can include personal belongings, people and reflections. This study runs outside the app and leaves the scan untouched.

Choose tracked camera times that show the same room from several angles. For example, the following samples clip 0 at 13.5 and 46.1 seconds, plus clip 1 at 5.6 seconds. Replace the directory and times for other recordings.

```sh
scan="$PWD/scans/example"
out="$PWD/build/comparison"
uv run --script tools/room-study/reconstruct.py "$scan" "$out" --test 0:13.5 0:46.1 1:5.6
godot --path game --resolution 768x576 --script "$PWD/tools/room-study/study.gd" -- "$scan" "$out"
```

The input needs mesh.bin, points3D.ply and the numbered 1920 × 1080 landscape camera videos and pose logs saved by the game. The script uses the game's 4:3 centre crop and a 180° display rotation. Missing observations or a missing clip require choosing different times. The Godot project must have its resources imported first.

The script reserves the selected frames and 0.75 seconds either side in each clip. Up to 154 other camera frames supply texture. The mesh and point cloud still use the complete recording. Visibility comes from a depth buffer at each camera position. The algorithm prefers close, front-facing views and neighbouring faces sharing a photo. Shared vertex colours reduce visible exposure changes. Uncovered triangles fall back to the nearest coloured point.

Compare real-*.jpg, base-*.jpg and study-*.jpg at matching camera poses. The baseline uses the current game generator. The study renders a static unlit mesh with the recorded lighting. Its colour agreement alone cannot establish accurate geometry. Thin furniture, occlusion, missing depth and mirrors can produce visible errors. The study does not generate collision, routes, editable furniture or a mobile asset. Per-room art direction remains a separate experiment.
