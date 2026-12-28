# TPS camera (Issues #34 and #86)

What the camera does today, why, and how it is measured. Everything lives in `player.gd` (`_update_camera` and the `_cam_*` helpers). Ideas that were tried and dropped are recorded in Issue #34, not here.

## Goals (kako-jun)

- Never inside the rock, never creeping up on the avatar, never a sudden jump, no jolt when it touches something: the camera must not cause motion sickness.
- A calm, floaty start (space feel) but a quick stop: no long tail, no overshoot.
- The look direction follows input directly; only the camera position has inertia.

## Design

Everything is a continuous function. There is no ray/shape cast and no switch on contact.

1. **Target (`want`)**: eye - view_forward * `CAM_ARM` + a small lift. In gravity (facet mode) the arm's elevation is floored by `_cam_orbit_offset`: a bisection (12 steps, about 3.4 mm resolution) finds the lowest elevation whose camera point keeps `CAM_CLEARANCE` above the collision shell, then a soft-max (`CAM_SOFT`) blends it with the player's elevation. The arm is never shortened. If even the highest elevation (1.2 rad) is not enough, that elevation is used.
2. **Spring**: a critically damped spring (exact step, so it is frame-rate independent) follows the target. Its time constant is `CAM_START_TIME` while the target moves and `CAM_STOP_TIME` when the target brakes or rests (weight `_cam_w`, filtered over 0.05 s). The stiff weight is withheld while the camera is still far (> 0.25 m) from the target, so a one-frame stop (a landing) does not slam the camera.
3. **Final constraints** (`_cam_constrain`, 4 passes of soft-max): minimum distance to the eye (`CAM_MIN_DIST`) and minimum height above the collision shell (`CAM_CLEARANCE`), the latter last. The correction (final position minus spring state) is low-passed with `CAM_CORR_TIME`, so a camera falling onto the shell is pushed out over a few frames instead of in one.
4. **Gravity entry**: at initial spawn the camera starts on the local horizon with 12 degrees of downward pitch, before the first draw. On later entries the target switches from the drift offset to the facet orbit. The difference at entry is blended out over `CAM_GIN_TIME` (the offset is blended, so the target keeps moving with the avatar). A camera cut (shift teleport, FPS to TPS) cancels the hand-over.
5. **Horizon**: carry the full ground frame along the shortest arc toward radial up on each physics tick. This parallel transport preserves the local look angles through a walk around the rock without reprojecting a fixed world direction at the poles. The rate limit eases in on gravity entry. FPS uses the same horizon and direct local look. Drift keeps its free look.
6. **Framing**: carry the TPS spring position and its previous target around the avatar by the same rotation. Rotate its velocity and terrain correction with them. This keeps curvature from accumulating tracking error. The carry fades from full at 0.08 rad of horizon error to zero by 0.22 rad, so a large tilt on landing does not swing the camera around the whole rock. Translation, local bumps and manual orbits still use the spring. For sudden large changes, the spring time constant increases to limit the target drive term to 150 m/s². Damping and terrain avoidance also affect actual acceleration. The shift ray follows the rendered camera.
7. **Camera cut**: a shift (teleport) places the camera with the avatar at once. The shift has a brief dimming veil.
8. **Body**: the capsule and the body visuals stand on the true surface up (not on the facet basis), so the boot edges do not sink.

The drift camera (outside gravity) uses the same spring, so it is lazier than the old exponential smoothing (time constant about 0.07 s). That is intended.

## Constants (top of `player.gd`; no settings UI)

| Constant | Value | Meaning |
|---|---|---|
| `CAM_ARM` | 5.2 m | Arm length (never shortened) |
| `CAM_ORBIT_ACCEL` | 150 m/s² | Spring target drive limit during a large orbit change |
| `CAM_START_TIME` | 0.12 s | Spring softness while the target moves; the camera reaches 90% speed in about 3x this |
| `CAM_STOP_TIME` | 0.06 s | Spring stiffness once the target stops |
| `CAM_CLEARANCE` | 0.5 m | Minimum height above the collision shell (final position) |
| `CAM_MIN_DIST` | 3.0 m | Minimum distance to the eye; the soft-max lets it sag slightly in the worst case |
| `CAM_SOFT` | 0.15 rad | Soft width of the elevation floor |
| `CAM_SOFT_POS` | 0.15 m | Soft width of the final-position guarantees |
| `CAM_CORR_TIME` | 0.04 s | Low-pass on the final constraint's correction |
| `CAM_GIN_TIME` | 0.25 s | Target hand-over when gravity takes over |
| `FACET_EASE_TIME` | 0.3 s | Ease in the rotation limit on entry |
| `FACET_REBASE_RATE` | 1.8 rad/s | Maximum turn rate toward radial up |
| `FACET_FOLLOW_GAIN` | 18/s | Exponential response to the remaining horizon error |

The 5.2 m arm (#69) leaves room for text floating above the avatar and shows more of the surrounding ground without widening the field of view. The minimum eye distance remains independent.

## Known limits

- **Gravity entry, worst case**: falling onto the rock at about 10 m/s while looking steeply up (pitch 0.8) still produces a camera acceleration of about 480 m/s2 at 60 Hz in one frame series. It is milder at 30 / 10 Hz and for gentle entries.
- **Rooms**: the carved room (3.2 x 2.6 x 3.6 m) is smaller than the arm, so once the avatar is inside (radius about 4.8 m or less) the camera sits behind a wall and the avatar is hidden. The window mouth and tunnel are fine. The old camera behaved the same.
- **Only the home asteroid**: clearance uses `_collision_radius` of the home asteroid. Other rocks, debris and any new collider are not considered.
- **Hard stops**: if the avatar stops in one frame from a dash (8.5 m/s), the camera needs about 0.3 s to settle (walking-speed one-frame stop: 0.22 s). A normal key release does not do this.
- **Cost**: `_cam_orbit_offset` calls `_collision_radius` about 14 times per frame (about 0.2 ms per call on a desktop). Real-phone load: Issue #28.

## Planet walk (#86)

Run `godot --headless --fixed-fps 60 --script res://tools_shots/planet_walk.gd` from the project root. This checks sustained movement, the avatar’s projected position and elevation relative to the changing local horizon. Use the rendered game to check perceived comfort.

## Measurement (historical, 3.4 m arm before #69)

Headless Godot (`godot --headless --path . res://tools_shots/<harness>.tscn`) with real input, at 60 / 30 / 10 Hz physics.

- `clip_camtrack.tscn` (`CLIP_TICKS=60|30|10`): per scenario (look sweep, dash + look up, walk back, jump/land, gravity in/out, window, window drop, room walk): minimum clearance above the visual shell, minimum distance to the avatar's eye, maximum camera acceleration / jerk, horizon rate. Start/stop response (`CAMS`, `CAMSTOP`). Options are in the file header (`CLIP_CSV`, `CLIP_ONLY_START`, `CLIP_ONLY_GIN`, `CLIP_HARDSTOP=1|dash`). Teleports cut the camera and the frames after a cut are ignored.
- `clip_events.tscn`: screenshots of a shift and a window approach (`CLIP_OUT=prefix`, needs a display: `xvfb-run`), the line eye to camera against colliders (`WALL`), and the hand-over cases (`GIN`: plain, right after a shift, FPS to TPS; the largest one-frame camera move).
- `clip_measure.tscn` (feet sink over many spots/headings), `clip_series.tscn` (per-frame sink after a teleport/drop).

Definitions: clearance and distance are measured for the final camera position. Acceleration is the second difference of the camera position relative to the asteroid. Stop response uses the spring state (`_cam_pos`, before the final constraint) against its target `want`: `t_av` = avatar within 1 cm of its final rest, `t_tgt` = camera within 1 cm of the target, `t_rest` = camera within 1 cm of the final target, `lag = t_tgt - t_av` (signed), all after key release.

### Results (60 Hz unless noted; acc in m/s2)

Measured 2026-12-17 with Godot 4.8-stable, headless, at 60 / 30 / 10 Hz physics, by `clip_camtrack.tscn` (`GIN` rows by `clip_events.tscn`). The numbers go stale on re-measurement.

| Scenario | Min clearance (m) | Min distance (m) | Max acc |
|---|---|---|---|
| Look sweep | 0.77 | 3.36 | 60 |
| Dash + look up | 0.68 | 3.12 | 163 |
| Walk back | 0.74 | 3.23 | 18 |
| Jump / land | 0.80 | 3.26 | 20 |
| Gravity in | 0.34 | 2.72 | 483 |
| Window | 0.74 | 3.22 | 137 |
| Window drop | 0.87 | 3.32 | 59 |
| Room walk | 0.76 | 3.41 | 21 |

Horizon rate at gravity entry: 1.15 rad/s. At 30 / 10 Hz the minimum distance is 3.1 or more, the clearance 0.7 or more, and gravity in is 64 / 44 m/s2.

Start and stop (top speed 3.9 m/s), times in seconds after key release:

| Hz | 90% speed | t_av / t_tgt / t_rest / lag | Overshoot |
|---|---|---|---|
| 60 | 0.37 | 0.38 / 0.37 / 0.43 / -0.02 | 0 |
| 30 | 0.37 | 0.33 / 0.33 / 0.40 / 0.00 | 0 |
| 10 | 0.40 | 0.40 / 0.30 / 0.40 / -0.10 | 0 |

One-frame stop (`CLIP_HARDSTOP`), 60 Hz: walking (3.9 m/s) t_tgt 0.22 s; dash (8.5 m/s) t_tgt 0.32 s.

Hand-over cases (`GIN`, largest one-frame camera move after entering gravity): plain 0.43 m, right after a shift 0.04 m, FPS to TPS 0.04 m.
