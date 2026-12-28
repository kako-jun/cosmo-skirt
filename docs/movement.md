# Movement and input model

Implemented in `player.gd` / `asteroid.gd` / `uchumushi.gd`. The list of inputs is in [hud.md](hud.md) (操作説明); the TPS camera is in [camera.md](camera.md).

## Transparent ground (facet)

Entering gravity starts a local ground frame (facet) at the current horizon. The frame then follows radial up continuously, carrying the player's heading and pitch around the sphere. Walking forward keeps a level look tangent to the surface, even when a long walk crosses a world pole. Manual yaw and pitch remain local to this frame. The physics capsule and visible body use the exact radial up. See [planet following](camera.md#design) for the camera response. Fall speed is capped at 14 m/s. Leaving gravity retains the last view for free drift.

## Controls

- **Twin-stick everywhere**: left stick / WASD = move, right stick / mouse = look, pad A/B = rise/sink (A also jumps), LB = dash, RB = shift. Both sticks use radial dead zones (move 20%, look 15%). Travel beyond the threshold maps continuously from zero to full speed, capped even on diagonals (#69).
- **Dash** (Shift): a `DASH_IMPULSE` 7.5 m/s sole-thruster burst, `DASH_COOLDOWN` 0.8 s. On the ground the burst is sustained for `DASH_TIME` 0.35 s at `DASH_SPEED` 8.5 so the walk lerp cannot eat it.
- **Uchumushi-field shift** (Q / right mouse): an instant move to the camera's aim point (`SHIFT_RANGE` 12 m, stops 0.9 m short of a hit surface; a point in empty space is fine). `SHIFT_COOLDOWN` 1 s, costs `SHIFT_GAS_COST` 5 potato gas from the home rock. A fading additive streak marks the path and the 宇虫 cloud flares along it. The destination is validated with a capsule shape query (backing off along the ray if needed). A gas-starved shift is refused at booking with nothing moved; one booked with a full tank but drained before the executing physics frame aborts free; a shift cancels any in-flight ground dash. Fades: [fades.md](fades.md).
- **Touch, no buttons**: left-half drag = floating move stick, right-half drag = look; a two-or-more-finger downward swipe on a half fires that hand's current tool (`tool_used` signal; the HUD reports which tool, see [hud.md](hud.md)). A touch that starts on a hand-tool icon (bottom corners) belongs to the HUD and never reaches the stick or the look drag. The split is by viewport fraction, so portrait uses the same scheme. Lifting a right-half look finger does not re-origin the left stick. Touch input is protected from Godot's touch-to-mouse emulation (`emulate_mouse_from_touch=false` in `project.godot`), which would otherwise double-route drags into mouse look.
- **Invert**: camera up/down and left/right invert apply to every look input (mouse, touch drag, right stick); see [ui.md](ui.md).
