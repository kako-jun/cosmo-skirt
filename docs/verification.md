# Verification and development tools

## Local Godot

Binary: `~/workspace/tools/godot/godot` (symlink to `Godot_v4.8-stable_linux.x86_64`, Godot 4.8 stable, official build `6b1d9928d`).

## Headless checks

```sh
# Version
~/workspace/tools/godot/godot --version

# Import / filesystem scan (should finish with exit 0 and "[ DONE ] first_scan_filesystem")
~/workspace/tools/godot/godot --headless --path ~/workspace/cosmo-skirt --import

# Script parse check for the main script
~/workspace/tools/godot/godot --headless --path ~/workspace/cosmo-skirt --check-only --script res://main.gd

# Smoke-run the main scene headless (prints "Cosmo Skirt: main scene ready")
~/workspace/tools/godot/godot --headless --path ~/workspace/cosmo-skirt --quit-after 10

# Bundled font covers every glyph used in code
uv run --with fonttools --with brotli python3 tools/build_font.py --check
```

A Web export (exit 0, see [web-deploy.md](web-deploy.md)) closes a pass.

## Functional harness: `tools_shots/func_check.tscn`

Instances the real main scene and checks it with real physics:

```sh
godot --headless --path . res://tools_shots/func_check.tscn
```

It prints `FUNC ...` lines. What it covers and the values it is expected to report:

- landing on the shell: rests at ~6.94 m from the centre vs 6.91 nominal (diff 0.03), `on_floor` can be false at some spots on the shell (printed for information, not asserted);
- moss to air: 6.0 after 3 s; potato to gas: 4.5 after 3 s; gas burn moves the rock 1.08 m in 1 s;
- avatar systems: face variants (girl locks, monster horns), blink lid, sole-thruster material, emblem texture, hagoromo (2 ribbons x 38 vertices, live: max vertex move >1 m across a drape-to-drift sample), sleeve pivots;
- front cloth: 2 panels, 2 collar strips (46 vertices each, nonzero motion over 0.35 s measured from the CPU positions sent to the renderer, since headless mesh readback misses streamed updates), mask present (246 vertices), mask lip 45 deg at the bottom vs 50 deg at the top, face and lid pitch equal per variant;
- controls ([movement.md](movement.md)): the facet follows the changing surface during a walk and the look direction stays fixed relative to it ([planet walk](camera.md#planet-walk-86)); ground dash ~2.9 m in 0.4 s and drift dash ~2.7 m, both cooldown-gated; shift 9.2 m from the TPS camera (12 m from the camera), gas 30 to 25, second shift blocked; surface-aimed shift stops with >= 0.6 m clearance; gas-starved and drained-before-execution shifts abort free; touch move stick reads (0.67, 0) for a 60 px drag; a two-finger swipe fires the right hand's tool once;
- hand tools ([hud.md](hud.md)): 4 tools held from the start (left 0, right 1); a 0.4 s long press on an icon claims the touch and opens the ring (not open at 0.1 s), dragging onto item 3 and releasing makes the left hand hold it (right untouched, `tool_changed` emitted once) and the icon dims out and back; a short tap changes nothing; releasing off every item changes nothing; both hands can hold the same tool; a press away from the icons is not claimed; Z held opens the ring and key 2 picks tool 1; ring items sit on a circle of 90; through the real input path (`Input.parse_input_event`): an icon touch is claimed and `player._touches` stays empty, a second finger on the other icon is swallowed, one away from the icons reaches the player, a cancelled touch over an item closes without a pick, Z hold + key 3 picks tool 2, and focus loss closes the ring without a pick; the 8 tool messages (2 hands x 4 tools, used / swapped) fit 250 wide in 2 lines. `FUNC ok <name> ok=true|false` lines carry these verdicts; the harness exits 1 if any is false (`FUNC summary: failed=[]`);
- HUD ([hud.md](hud.md), [hud-view.md](hud-view.md)): azimuths inner 0 / hem 90 / outer 180 / hem 270, elevations +90 / 0 / -90, layout non-overlap in all 7 layouts and both input kinds (hand-tool icons clear of every block, open rings on screen and apart), the live feed holds 9 debris rocks.

Run it after any change to player, asteroid, HUD or main. The figures above were last recorded in the pass that introduced each check; the harness itself is the source of truth.

## Screenshot and measurement harnesses (`tools_shots/`)

Each `shots_*.tscn` renders fixed framings (clock pinned through `meteor_time_override` / `comet_progress_override`, player pinned at rest where needed) into `shots/`. Output files are named in the scripts.

| Harness | Subject |
|---|---|
| `shots_v2` / `shots_v3` | rock surface, interior, wide views (v2 textures, v3 toon + budget) |
| `shots_v4` | avatar portrait, faces, interior lamp |
| `shots_v5` | nebulae, comet, meteors |
| `shots_v6` | kimono back/front, sole thrusters |
| `shots_v7` | galaxies (hides uchumushi and player visuals) |
| `shots_v8`, `shots_v8b` | hagoromo drifting / at rest (v8b pins velocity and position at the rest point; unpinned takes stream the ribbons upward because the trail system reads the settling velocity as falling) |
| `shots_v9` | giant nebula at peak, former black-disc direction |
| `shots_v10` | controls: TPS walk, just after a shift |
| `shots_v11` | face portraits (zero-G close front) |
| `shots_v12` | sky colours (red cloud, giant in emerald) |
| `shots_v13` | front cloth and mask portraits |
| `shots_v14` | mask chin framing, blink lid through the hole |
| `shots_v15` | HUD in landscape and portrait |
| `shots_tool9` | hand-tool icons and an open ring; user args `NAME [touch] [ring_l\|ring_r] [key]` -> `shots/tool9/NAME.jpg` |
| `shots_hud63` | HUD at a given resolution; user args `NAME [touch] [popup]` -> `shots/hud63/NAME.jpg` |
| `shots_skirt`, `shots_kimono`, `shots_ears`, `shots_mote`, `shots_fade` | before/after pairs for the skirt, kimono flutter, ears, uchumushi count, fades |
| `check_ears` | ear base ring vs the real helmet faces |
| `bench_skirt`, `bench_kimono` | CPU cost of the cloth updates |
| `shots.tscn` (first Phase 1 set), `shots_fix2`, `shots_retake` | the original sky / window / HUD / greenery framings (the latter two are retakes of single shots) |
| `clip_*` | camera measurements, see [camera.md](camera.md) (fades: `tools/fade_metrics.gd`, [fades.md](fades.md)) |

Screenshots in `shots/` are evidence for the matching pass; stills cannot judge motion (cloth flutter, drifts), which is only verifiable in play.

## Agent bridge

The project is wired to the hybridindie Godot Editor MCP bridge, so an AI agent can drive a live Godot editor (scene authoring, inspection, runtime) over a localhost WebSocket.

- Package: `godot-editor-mcp` v2026.12.11 (stable channel, matches the addon's version), installed with `uv tool install godot-editor-mcp` (`~/.local/bin/godot-editor-mcp`).
- Addon: `godot_mcp_addon.zip` from the hybridindie/godot-mcp release, unzipped into the project root as `addons/godot_mcp/`, enabled in `project.godot` under `[editor_plugins]`. The addon connects out to the server's bridge at `ws://127.0.0.1:9080`; server and editor can start in either order.
- Checks: `godot --headless --path . --import` after the addon install exits 0; `godot-editor-mcp doctor --project .` reports python, uv, godot 4.8, project, addon version match and addon enabled all `[ok]` (the bridge check reports not-reachable while neither server nor editor runs, which is expected); a headless editor session (`godot --headless --editor --path .`) connects to the bridge with the server running.
- Driving the bridge from a real MCP client is tracked in #66.
