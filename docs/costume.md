# Avatar and costume

The default guest avatar is a chibi mascot in a fictional kimono spacesuit (`player.gd`, plus `skirt.gd` and `ears.gd`). Everything is procedural except the three face illustrations and the optional crest PNG. Shading is the shared toon material ([world.md](world.md)). **V** toggles TPS/FPS (the body hides in FPS and every per-frame body update stops), **X** cycles the face; both switch behind a short dip-to-dark ([fades.md](fades.md)).

The shared toon shader converts tangent-space normals only for UV-mapped world materials (#69). Flat suit surfaces use their own normals directly. This prevents moving stripes on the helmet and ears in GL Compatibility while keeping the rock’s triplanar normals intact.

## Body

- **Proportions**: big round helmet, small round torso, stubby arms and legs. The fingerless hands and feet taper to single cool white points (#71). The right hand holds a small digging pick.
- **Palette**: a summer yukata in muted mid-blue, with matching sleeves, a cool white half-collar meeting the rounded helmet directly (#75), a deeper blue obi with a narrow aqua cord, and a small back knot.
- **Life**: procedural idle bob and soft squash, arm/leg swing in opposite phase (stride driven by actual speed), a floaty open-arm pose in zero-G, a slight lean into walks. All exponential/delta-driven, frame-rate independent. The capsule and the body visuals stand on the true surface up, facing the view's yaw with no look-pitch tilt.
- **Follow light**: a soft helmet-lamp omni (energy 0.55, range 4.5 m, warm white, no shadows) follows the helmet every frame (top-level, so it works in FPS). Measured in the room interior: wall mean luminance +5.4 % vs lamp off, 0 % blown pixels.
- **No backpack, propulsion in the soles**: each pointed foot carries a recessed cyan heel light on one shared emissive material; `_animate` drives the glow (brighter the faster you drift, a faint ember at rest).
- **Back emblem**: a square crest panel (cream frame plate + unshaded QuadMesh) on the back, default crest drawn procedurally (indigo roundel with a cream four-point star over pleat stripes in cream / vermillion / tea-green / mustard, on a cream field with a double indigo frame). Replace it by dropping a PNG at `res://emblem.png` or calling `set_emblem_texture()`.

At assembly the obi and knot share one surface, the three steel parts of the pick share another, and each pair of shoulder clasps, side locks and horns uses one surface (#69). Each group keeps its original parent and material. The two face accessories remain independently switchable.

## Face and mask

- **Visor** (`visor.gdshader`): a see-through bubble with only a thin reflective layer (faint blue gradient, diagonal highlight streaks toward the top, a hint of reflected starfield, fresnel gloss; alpha ~0.10 straight-on).
- **Faces**: three variants, boy / girl / monster, from generated illustrations (`faces/face_boy.png`, `face_girl.png`, `face_monster.png`; 1600 px originals kept as `faces/face_*_src.png`). The flat magenta generation background was keyed to transparency (distance-based alpha + despill + feather), resized to 512 px, pre-flipped to the patch's sampling convention. The skin comes from the illustration, with a dark backing behind the transparent jawline. The tinted hair cap and the girl's side locks fit inside the mask. The monster has two horns.
- **Face patch**: `_make_face_patch_mesh`, azimuth -70..70 deg, elevation -45..71 deg, on the head sphere. Per-variant square re-crops put the face at ~80-89 % of the canvas height. A cool contact shadow is baked into the face and blink meshes from 33 to 51 degrees off the opening axis before variant pitch (#69). It leaves the centre untinted and adds no draw calls.
- **Black mask frame**: a spherical annulus facing straight forward, with a 50 degree opening radius and a thin lower lip (45 degrees at bottom centre). The larger opening leaves space for the jaw below the eyes (#75).
- **Per-variant face pitch**: boy 7 degrees down, girl 9 degrees down, monster level. The face and blink overlay share the same angular span and pitch. All three eye bands sit about 11 degrees below the forward axis.
- **Blink**: a pair of separate lids with closed-eye arcs, scaled by `lid_scale` around each eye centre, fades in and out over `BLINK_FADE` 0.07 s every few seconds. The closed lids cover the irises at full opacity and feather only along their edges. Colours match the artwork at the bridge of the nose.
- **Pitfall**: Godot front faces wind **clockwise** seen from outside; a hand-built ArrayMesh with counter-clockwise indices is back-face culled and renders nothing (the face patch did, until the index order was flipped). The emblem must be a QuadMesh; a BoxMesh crest sank into the torso capsule.

## Kimono front

- **Overlap (左前)**: two parametric panels on a capsule-parallel shell around the torso (`_chest_surf` / `_front_panel_mesh`). The wearer's-right panel lies under (deeper blue, offset 0.005); the left panel overlaps it (offset 0.016). The over panel's free edge follows `_seam_phi(y)` (near the centre at the throat, diagonal down to +38 deg at the obi). Both panels tuck behind the obi and into the helmet.
- **Collar band as cloth**: two segmented strips (22 segments x 2 vertices) with positions streamed each frame in `_update_front_ribbons`, with a procedural cool white cloth texture with pale edging that fades out near the neck, a travelling sine lift starting at zero at the neck and growing toward the free ends, a zero-G end float and an exponentially smoothed velocity lag. The main strip runs from the left of the neck to the throat crossing, then diagonally along the seam (6.5 deg inside it) to the obi, where its tip tapers and dips under the over panel; the short sub strip is the other leg of the neck V. Surface offset is clamped into per-strip floor/ceiling bounds and the lag is projected onto the shell's tangent plane, so nothing sinks through the panels (probe: 0 vertices below the panel surface, worst margin +0.0023).
- **Panel flutter**: the over panel's free edge (toward the seam, lower half) lifts off the chest on slow travelling sines (`_panel_lift`), stronger when walking or in zero-G with a visible ripple between the fixed neck and obi even at rest; it never goes below its base shell. The collar strip rides the panel with a larger wave. Constants in `player.gd`: `PANEL_FLUTTER_AMP` 0.036, `PANEL_FLUTTER_REST` 0.82, `PANEL_FLOAT_LIFT`, `RIB_WAVE_GAIN`, `RIB_ROOM`.

## Hagoromo and furisode sleeves (tennyo / hiten robe)

Light approximation only: no cloth physics, just parametric curves and damped springs, frame-rate independent.

- **Hagoromo ribbons**: two 1.15 m ribbon strips from clasps at the shoulders, each an `ArrayMesh` strip (18 segments x 2 vertices = 36 triangles) rebuilt every frame in `_update_hagoromo`. A smoothed trail direction chases a target built from the rest pose and the body's velocity (ribbons stream against the motion; the chase rate rises with speed), plus an upward curl growing with t^2 in zero-G, a downward sag on the ground, and two travelling sine waves on perpendicular axes. The shoulder ends stay pinned. Integrating the wave rate keeps the motion continuous when speed changes. Procedural 128x256 texture: muted blue to blue-grey gradient, soft cross-stripes, blue edge lines, tiny kinari sparkles; toon shader double-sided.
- **Furisode sleeves**: the arm pivots sit 0.245 m either side of centre. Rounded sleeve caps emerge from inside the torso, with a long hanging sleeve bag (slim flattened tapered cylinder behind the forearm) on its own pendulum pivot, driven in `_update_sleeves` by two damped springs (K=55, C=5, angles clamped +-0.65 rad) excited by the arm's angular acceleration, the body's local acceleration and a gentle two-axis sway with separate left and right phases, present at rest and amplified in zero-G.
- Cost: two fewer trim meshes after #71; per frame two 38-vertex strip rebuilds and two spring integrations.

## Waist skirt (`skirt.gd`)

The game's motif, worn by everyone. One ring of `PANELS` = 10 muted blue cloth panels (`COLS` 3 x `ROWS` 5) flaring over the hakama, a single `ArrayMesh` (1 draw call) with only positions streamed each frame while the body is visible. The hem sits at -0.42 m in rig space (0.305 m below the waist) with an extra 0.035 m lift in zero-G. A three-crest travelling wave lifts the edge by 0–16 mm without extending it downward. All panels share one 64 × 64 mipmapped tonal blue ripple print generated at startup. The suit sits 0.10 m higher on the legs to show the points below the hem while keeping foot contact and the collision capsule unchanged. It flutters like the collar ribbons: `Skirt.ribbon_lift()` is the shared travelling-sine function (the collar strips call it too), stronger with walking / zero-G, with the same velocity lag; the waist is pinned, the radial wave runs at 82% of the collar rate, and troughs rest on the base shell. Shape, length, panel count, flare and flutter are named constants at the top of `skirt.gd` (`HEM_FLARE`, `WAVE_GAIN`, `LAG_MAX`, `FLOAT_LIFT`, ...). Before position streaming, cost was ~0.19 ms CPU per frame natively (`tools_shots/bench_skirt.tscn`).

## Cat ears (`ears.gd`)

Two white rounded-cone ears on top of the helmet, one `ArrayMesh`, one draw call, 112 triangles in total (56 per ear); they hide with the body in FPS. Height, width, thickness, position, tilt and tip roundness are named constants. Every vertex of each ear's base ring is slid back along the ear axis to lie `EAR_RIM_SINK` (10 mm) inside the ideal helmet sphere (the low-poly SphereMesh(18,9) faces dip up to ~4.6 mm below the ideal sphere; checked against the real faces by `tools_shots/check_ears.tscn`), so the flat base never floats off the shell.

## Budget

Avatar about 5,400 triangles as measured 2026-12-13, plus about 500 for the hagoromo/sleeves. See [performance.md](performance.md).

## Tail antenna (Issue #73)

A single blue cable with a pale aqua water-drop receiver descends inside the waistband, passes between the feet below the hem and curves out behind the suit. The fixed elbow sits 0.12 m below the resting skirt and extends 0.72 m aft before the flexible section begins. No slit or hole is required. The free section drifts at rest, lifts in flight and trails local velocity with progressively longer response times toward the tip. The tube uses 27 six-sided rings and a separate droplet. The rest Bézier curve and ring radii are computed once when the suit is built (#69). Its animation pauses with the suit in first person.
