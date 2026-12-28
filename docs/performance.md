# Performance: one configuration, no quality settings

There are no quality tiers and no `?quality=` parameter (Issue #30). Every device, PC or phone, runs the fastest configuration, set in `main.gd`:

- the 3D view renders at **0.6x resolution** (`SCALE_3D`); the HUD and the settings UI stay at native resolution ([ui.md](ui.md));
- the sky's radiance cubemap is the smallest size (`SKY_RADIANCE_SIZE` 32): the sky shader uses `TIME`, so Godot would re-render a 256x256x6 cubemap every frame although nothing reads it (flat ambient colour, only roughness-1.0 materials, no reflections), and the change is invisible. If Godot requests a cubemap pass, the shader outputs black without computing the sky. Restore sky shading there before enabling sky lighting or reflections. The visible indigo wash and clouds share one bilinear lookup per evaluated hemisphere in the [baked density map](world.md#half-star-sky-skygdshader), replacing ten value-noise evaluations per hemisphere;
- on the dark hemisphere, one additional bilinear lookup in the [outer echo map](world.md#half-star-sky-skygdshader) replaces the three star layers, bright halos and spiral galaxy evaluation (#83). The 2048 × 1024 map uses 6 MiB of RGB8 data before GPU-specific padding. Animated events and cloud drift are still computed every frame;
- anything else measured to cost frame time without a visible change is applied unconditionally.

The target is 60 fps on phones in the browser. The measurements behind these choices are in the Issue #30 comments; screenshots in `shots/perf30/` (`shots/perf28/` is from the retired quality tiers of Issue #28).

## Asteroid detail

The active camera’s projection and logical viewport height give the estimated diameter of the 6.04 m base-radius shell in pixels (#81). Leaving the asteroid, the shell switches to medium detail below 300 px and far detail below 100 px. Returning, it switches to medium above 120 px and near above 340 px. This hysteresis keeps small camera movements from switching meshes repeatedly. A camera inside the gravity field always uses the full mesh and full-size pebbles. Outside, the effective diameter is at least 341 px times the gravity radius divided by camera distance to the centre. On short screens this keeps the first frame outside the boundary at full detail and lets the pebbles shrink gradually as the camera recedes.

The 44 surface pebbles shrink smoothly from 260 to 140 px of shell diameter, then their MultiMesh is hidden. A single material parameter scales each pebble around its local origin without rewriting instance positions. The nine orbiting rocks keep their size and visibility. The [shell grids](world.md) are built once at startup.

## Budget (measured 2026-12-13; the avatar has grown since)

- Whole scene static: **27,200 triangles / ~26 mesh draw calls** (shell 13,782; CSG body 2,258; pebbles 6,160 in 1 draw; debris 1,260 in 1 draw; moss 1,728; avatar ~2,000 at that time). The engine's Performance monitors under real rendering read 25,814 primitives / 51 draw calls per frame at 1280x720.
- Avatar: 5,406 triangles as measured 2026-12-13 (scene about 30 k), plus about 500 triangles / 8 draw calls for hagoromo and sleeves; the skirt is 1 draw call (~0.19 ms CPU per frame natively); cat ears 112 triangles, 1 draw call; uchumushi 35 motes, 2 draw calls.
- Sky: the former procedural sky used about 4 fbm evaluations plus hash star layers per pixel. The baked map now replaces those fbm evaluations while the bright hemisphere’s stars remain procedural. Galaxies are gated by an angular test, so only pixels inside a disc pay for noise; the extra giant-nebula blob reuses the already-computed fields.
- Per-frame CPU for cloth (hagoromo, collar strips, skirt) stops while the body is hidden (FPS).
- Skirt and collar strips (#69) allocate uncompressed dynamic surfaces once and stream packed 3D positions at byte offset zero. Their UVs, normals and triangle indices are fixed. The instances use conservative custom bounds because streaming positions does not recompute the bounds. The 0.19 ms figure above predates streaming.
- Benchmarks: `tools_shots/bench_skirt.tscn`, `tools_shots/bench_kimono.tscn`.
