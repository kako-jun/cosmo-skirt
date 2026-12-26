# World: sky, rock, wildlife, ecosystem

The main scene is built from code in `main.gd`. This page is what the world contains today. The avatar is in [costume.md](costume.md), movement in [movement.md](movement.md).

## Half-star sky (`sky.gdshader`)

A custom sky shader. The inner half of the sky (toward -Z) is a blue-leaning cosmic indigo; the outer half has no stars of its own, only a dim, vertically flipped, slowly wavering mirror echo of the inner sky on near-black. The strict half/half split holds for every element below: events live on the inner side and reach the outer side only as the dim echo. No twinkling. Where bright sky elements overlap, the strongest RGB channel rolls off smoothly above 0.65 toward 1.0. All channels scale together to keep the star colours and limit white glare behind the avatar. Faint stars retain their brightness. The indigo wash follows a 30/70 blend of the two cloud fields and shares their mirror motion on the outer side.

- **Stars**: three star layers with size / brightness / colour-temperature variety, a sparse bright-star glow layer, denser micro-stars near the band. `star_tint(u)` walks a per-star hash through spectral stops (deep red, orange, warm yellow, white, blue-white, deep blue); whites and yellows dominate, red and blue ends are minorities.
- **Nebulae**: six large near clouds (teal-green OIII, magenta, H-alpha red, blue, a small amber accent, a small pink-magenta) plus a deep-blue central backdrop, all filled from two shared domain-warped fbm fields, so cost stays flat regardless of cloud count. They are meant to read as destinations. The H-alpha cloud is deliberately dark red (that line is naturally dim).
- **Moving nebulae**: the fields are sampled through `sky_drift()` (the sample direction sways a few degrees on minute-scale periods, ~9 min and ~4-6 min), and each blob's centre wanders (`wander()`, +-0.05 in direction space, 8-15 min periods). Stars, galaxies, meteors and the comet are not drifted.
- **Giant passing nebula** (`giant_nebula()`): one visitor cloud per 600 s cycle (`GIANT_PERIOD`): swells over p in [0.06, 0.30], dominates [0.30, 0.60], gone by 0.92. At peak it covers about half the sky, broken into emerald OIII wisps with a warm amber heart.
- **Galaxy band**: a soft river of cloud (indigo/violet/cyan wisps, a whisper of warm core), with `BAND_N` = normalize(0.3, 1.0, 0.2).
- **Five shaped spiral galaxies**: a true 3D disc plane per galaxy, view direction projected through it (gnomonic projection in disc-local coordinates), so one function reads face-on, tilted or edge-on from the disc normal alone. G1 hero grand-design spiral (8 deg, upper centre-left, radius ~18.8 deg); G2 Andromeda-like (68 deg, right, ~16.7 deg); G3 edge-on (84 deg) with a mid-plane dust lane, lower left (~15.1 deg); G4 small face-on (15 deg, ~8.5 deg); G5 small tilted (50 deg, ~9.6 deg). Anatomy: log two-arm spiral, warm core plus a round bulge, dust lanes beside the arms, star speckle concentrated in the arms. An angular gate rejects almost every pixel before any noise is sampled.
- **Shooting stars**: four staggered shader slots (pure direction math, no particles), periods 17-25 s, ~3-4 s flights with a squared fade envelope.
- **Giant comet**: a very large comet (tight bright head, broad halo, long cyan tail) crosses the inner sky over 26 s every 100 s, fading in and out at the ends. Path constants are deterministic.
- **Screenshot hooks**: `meteor_time_override` / `comet_progress_override` pin the events for screenshots.
- **Pitfall (fixed, keep in mind)**: `pow()` with a negative base is undefined in GLSL and returns NaN, which poisons every term it touches (a pure-black disc near the band poles). All `pow(1.0 - bd, k)` sites clamp the base with `max(1.0 - bd, 0.0)`. Path points of meteors and the comet must be normalised back onto the unit sphere before measuring distance to `EYEDIR`.

## Asteroid (`asteroid.gd`)

- A CSG sphere (radius 6) with a small room and one window tunnel carved by CSG subtraction (the combiner also generates collision), plus a warm light in the room.
- **Shell**: a noise-displaced ArrayMesh (base radius 6.04, outward-only hills and crater rims, a real hole at the window, grid 96x72) layered over the CSG body. `surface_height(dir)` gives the height for placing things. Its collision is a separate smoothed shell (`_collision_radius`, neighbour-averaged displacement + 0.03) whose faces are emitted with **reversed winding** versus the visual mesh; Godot's physics treats the visual winding as inward, which made the capsule sink and freeze.
- **Textures** are generated at startup from FastNoiseLite (albedo + derived normal, triplanar, always with mipmaps): grey-brown rock outside, darker warmer carved rock inside the room (also on the subtraction boxes, whose faces are the walls), patchy green moss, tilled soil, a leaf texture on crossed planes for potato plants. A single-sided emissive pane in the window tunnel glows warm from outside and is see-through from inside.
- **Gravity** is Mario Galaxy style: within `gravity_outer` = 13 m of the centre, "down" is the centre; strength ramps in across the outer 2.5 m. Jump off and you drift again. If the rock drifts while you stand on it, you ride along.
- **Detail scatter**: 44 surface pebbles and 9 slowly orbiting debris rocks, from one tiny 140-triangle mesh with analytic smooth normals, drawn as two MultiMesh draw calls.
- **Vegetation**: 6 moss patches (large, saturated) and a potato mound with five leaf planes. Both grow in over 5 s (see [fades.md](fades.md)).
- **Shading and lighting**: the art rule is low-poly + fine textures + toon shading (DS FF3 remake as the model), never PS1 faceting and never at the cost of 60 fps. `toon_shared.gdshaderinc` supplies two variants (`toon.gdshader` for the avatar and triplanar rock, `toon_uv.gdshader` for UV-mapped world materials with tangent-space normals) (3-step quantised diffuse with softened band edges, tinted fresnel rim) for the shell, pebbles, debris, moss, soil, leaves, the CSG interior and the avatar; the shell uses world-space triplanar with a second fine detail octave in albedo and normal. Warm sun, a soft blue fill from the star side (-Z), ambient low enough that the toon bands read, a warmer stronger interior lamp.

## 宇虫 (uchumushi, `uchumushi.gd`)

The noctiluca of this universe: tiny glowing particles drifting between rocks. A GPUParticles3D cloud of `COUNT` = 35 motes in a sphere of `RADIUS` 9 m, kept centred on the player by `main.gd` (position only, so it never swirls when you turn). Spawn is evenly staggered at any count (explosiveness 0, randomised lifetimes, preprocessed), so a low count thins the field without pulsing. Slow drift (0.04-0.16 m/s, no gravity), `LIFETIME` 45 s with smoothstep ease (alpha exactly 0 at spawn/despawn; details in [fades.md](fades.md)), cyan with hue variation toward blue-green. Two additive billboard passes (0.34 m halo + 0.10 m core, procedural radial-glow texture, no depth write): 2 draw calls. The shift (Q) makes the cloud flare along the path (`react_shift`). Both passes and the shift burst multiply their lifetime alpha by a smooth camera-distance fade, invisible within 0.45 m and at full strength from 1.8 m. This keeps a nearby glow from filling the view.

## Ecosystem loop (minimal form, `asteroid.gd` + `hud.gd`)

Two meters, air (空気) and potato gas (芋ガス), shown as top-left bars ([hud.md](hud.md)).

- **E** sends in moss (コケを送る): moss patches appear and air slowly rises.
- **F** plants potatoes (芋を植える): needs air >= 30; the potato patch appears and gas slowly accumulates.
- **G** burns 20 gas: the whole asteroid (your home) nudges off along the hem and slowly coasts to a stop.
- The shift (Q) costs 5 gas from the home rock.
