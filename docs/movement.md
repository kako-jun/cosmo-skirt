# Movement and input model

Implemented in `player.gd` / `asteroid.gd` / `uchumushi.gd`. The list of inputs is in [hud.md](hud.md) (操作説明); the TPS camera is in [camera.md](camera.md).

## Transparent ground (facet)

On entering a rock's gravity field a transparent ground plane (the facet) is generated at the avatar's feet, aligned to its facing. Look is yaw/pitch inside the facet frame (the horizon is the facet plane, always level), movement input is read in that frame, and the camera lives in that frame. Walking therefore gives the camera **no automatic rotation at all**. The facet's up re-bases toward the true surface normal only past 0.45 rad of divergence, easing at 1.8 rad/s while preserving the view direction (only the horizon re-levels). The physics capsule and the body visuals stand on the true surface up, not on the facet (a facet lagging the normal by up to 26 deg dipped the boot edges into the rock). Radial gravity remains only as the holding force (jump, capture from drift); fall speed is capped at 14 m/s. Drift in open space keeps the free-look basis.

## Controls

- **Twin-stick everywhere**: left stick / WASD = move, right stick / mouse = look, pad A/B = rise/sink (A also jumps), LB = dash, RB = shift.
- **Dash** (Shift): a `DASH_IMPULSE` 7.5 m/s sole-thruster burst, `DASH_COOLDOWN` 0.8 s. On the ground the burst is sustained for `DASH_TIME` 0.35 s at `DASH_SPEED` 8.5 so the walk lerp cannot eat it.
- **Uchumushi-field shift** (Q / right mouse): an instant move to the camera's aim point (`SHIFT_RANGE` 12 m, stops 0.9 m short of a hit surface; a point in empty space is fine). `SHIFT_COOLDOWN` 1 s, costs `SHIFT_GAS_COST` 5 potato gas from the home rock. A fading additive streak marks the path and the 宇虫 cloud flares along it. The destination is validated with a capsule shape query (backing off along the ray if needed). A gas-starved shift is refused at booking with nothing moved; one booked with a full tank but drained before the executing physics frame aborts free; a shift cancels any in-flight ground dash. Fades: [fades.md](fades.md).
- **Touch, no buttons**: left-half drag = floating move stick, right-half drag = look; a two-or-more-finger downward swipe on a half fires that hand's current tool (`tool_used` signal; the HUD reports which tool, see [hud.md](hud.md)). A touch that starts on a hand-tool icon (bottom corners) belongs to the HUD and never reaches the stick or the look drag. The split is by viewport fraction, so portrait uses the same scheme. Lifting a right-half look finger does not re-origin the left stick. Touch input is protected from Godot's touch-to-mouse emulation (`emulate_mouse_from_touch=false` in `project.godot`), which would otherwise double-route drags into mouse look.
- **Invert**: camera up/down and left/right invert apply to every look input (mouse, touch drag, right stick); see [ui.md](ui.md).
