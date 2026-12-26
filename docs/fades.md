# Gentle fades (Issue #50)

Design rule: nothing in the game appears, vanishes or switches abruptly. Everything either eases in and out, crossfades, or switches behind a short dip-to-dark. Constants are named at the top of each file.

## Inventory (15 items)

| # | What | Before | Now | Where / constants |
|---|---|---|---|---|
| 1 | 宇虫 motes | 7 s life, 1.5 s ramp-up | 45 s life; first and last 35 % ease (smoothstep), one gentle mid-life breath; alpha exactly 0 at spawn/despawn so re-placement is invisible; 35 ambient motes after #69 | `uchumushi.gd`: `LIFETIME`, `FADE_FRAC`, `PEAK_ALPHA`, `BREATH_LOW` |
| 2 | 宇虫 shift burst | alpha 1.0 on the first frame; a restart cut all motes off | 4 s life, 30 % ease-in, smoothstep out; not re-fired while alive (intentional: a restart would cut its motes off) | `BURST_LIFETIME`, `BURST_FADE_IN`, `BURST_PEAK_ALPHA` |
| 3 | Shift streak | 0.3 s, alpha 0.85 from frame 1 | 1.4 s, eased in over 0.35 s and out (always plays) | `player.gd`: `STREAK_LIFE`, `STREAK_FADE_IN` |
| 4 | Shift teleport (Q) | instant cut | still instant (move, aim, gas the moment you press; ~1 physics frame); a soft 0.15 s dimming (alpha 0.4 to 0) masks the camera cut; nothing happens on an aborted shift | `SHIFT_VEIL_ALPHA`, `SHIFT_VEIL_TIME` |
| 5 | Moss patches | popped in | grow in over 5 s (eased scale) | `asteroid.gd`: `GROW_SECONDS` |
| 6 | Potato patch (mound + leaves) | popped in | same | same |
| 7 | FPS / TPS (V) | body vanished, camera jumped 3.4 m | dip-to-dark crossfade, switch at the dark midpoint | `player.gd`: `DIP_OUT` 0.14, `DIP_HOLD` 0.05, `DIP_IN` 0.20 (~0.4 s) |
| 8 | Face change (X) | texture, hair locks and horns swapped at once | same dip. `set_face_variant` called directly (start-up init) still switches at once; fine, nothing is on screen yet | same |
| 9 | Blink lid | 0.16 s visible on/off | alpha fade, 0.07 s | `BLINK_FADE` |
| 10 | Settings popup | opened/closed instantly | 0.2 s fade; input state flips at once, and the overlay stops swallowing taps when the fade-out starts | `settings_ui.gd`: `FADE_SECONDS` |
| 11 | HUD texts (status, mode, help) | swapped instantly | 0.2 s crossfade | `hud.gd`: `TEXT_FADE` (`_swap_text`) |
| 12 | Shooting stars | ~1 s flights every 6.5-9.5 s | 3-4 s flights every 17-25 s, squared fade envelope | `sky.gdshader` (`MET0_*`, meteor slots) |
| 13 | Giant comet | 13 s every 47 s | 26 s every 100 s | `COMET_DUR`, `COMET_PERIOD` |
| 14 | Sound | n/a | the game has no sound, so nothing to fade | |
| 15 | Hand-tool ring and icon change (Issue #9) | n/a | the ring fades in and out over 0.1 s; a changed icon dims out over 0.1 s, then the new one fades in over 0.1 s | `hand_tool_ui.gd`: `RING_FADE`, `SLOT_FADE` |

Input during a dip: one V/X/Q pressed while a dip runs is queued (the latest wins) and runs right after it; it is not dropped. Headless harnesses can set `player.instant_transitions = true` to make the V/X dips run their switch immediately (it does not affect the shift, which is already instant).

Checked and left alone: minimap debris dots (clamped to the rim, never pop), stars/nebulae/galaxies (static), debris field, rock/window/lamp (always on), thruster glow (already lerped).

## Measurements

| | Before | Now |
|---|---|---|
| Largest alpha change of one mote in one 60 fps frame | 0.0103 | 0.0015 |
| Whole-screen luminance, largest frame-to-frame change (motes only, 45 s, real render under xvfb) | 0.501 | 0.0665 |
| Shift: press to move | immediate | 1 physics frame (~17 ms) |
| V/X dip total | - | ~0.4 s (24 frames) |
| Load time (preprocess 7 s vs 45 s; xvfb/llvmpipe, 3 runs) | ~1.64 s | ~1.64 s |

![fade metrics](fade50/fade_metrics.png)

The after-curve bumps (~21 s and ~31 s, 0.15-0.3) are a single mote's light swelling and fading as it passes near the camera; they are not the 0.0665 one-frame step.

60 fps on a browser or device was not measured: particle count and draw passes are unchanged and the dip rectangle is not drawn at alpha 0 (an estimate).

## Known limits

- A mote passing very close to the camera is cut by the near plane in one frame (whole-screen luminance step up to 0.0665). See Issue #59.

## Harnesses

- `tools/fade_metrics.gd`: per-mote alpha series (headless).
- `tools_shots/shots_fade.tscn`: per-frame luminance with `*iso` tags, plus functional checks (growth, dip, shift latency, popup, HUD text) with the `new` tag. Output defaults to `~/.cache/cosmo-verify/out/`.
- `tools_shots/func_check.tscn`: the existing functional checks (still pass).
