shader_type sky;

// Cosmo Skirt — half-star sky (Phase 1.8: dreamy near nebulae, meteors,
// giant comet; Phase 2.0: shaped spiral galaxies at several tilts;
// Phase 2.3: COLOUR VARIETY (user request) — stars get real colour
// temperatures (blue-white / white / yellow / orange / red, reds a
// proper minority rather than absent) and each nebula takes a colour
// from real nebula palettes (H-alpha red, OIII teal-green, magenta,
// blue, amber) instead of everything reading white-ish over the
// indigo base. The base stays cosmic indigo; colour is per-object.
// Phase 2.2: the nebulae MOVE — cloud fields drift on minute-scale
// periods, blob centres wander, and every ~10 minutes one giant nebula
// swells up to fill half the sky, dominates, then leaves. Phase 2.2
// also fixes the pure-black disc near the band pole: BAND_N was
// mis-normalised (|BAND_N| = 1.0124), so bd = |dot(d, BAND_N)| exceeded
// 1 within ~9 deg of the poles and pow(1.0 - bd, k) — undefined for
// negative bases in GLSL — returned NaN, poisoning the whole pixel).
// The inner half of the sky (toward `inner_direction`) is a FICTIONAL,
// dreamy cosmos — not a Milky Way recreation. Big colourful nebula clouds
// hang close enough to feel like destinations ("I want to go there"),
// shooting stars cross frequently, and every so often an implausibly
// giant comet travels a long arc and fades out. The galaxy band is still
// there but is built from the same nebula fields, so it reads as one more
// cloud structure instead of a single bright streak. The outer half has
// no sky of its own: only a dim, vertically flipped, slightly wavering
// mirror-echo of the inner sky (events included). No twinkling stars
// (no atmosphere); the base is blue-leaning cosmic indigo, never black.

uniform vec3 inner_direction = vec3(0.0, 0.0, -1.0);
// Screenshot/debug hooks: >= 0 pins the meteor clock / comet progress.
uniform float meteor_time_override = -1.0;
uniform float comet_progress_override = -1.0;

// True normalize(0.3, 1.0, 0.2). (The Phase 1.8–2.0 constant divided by
// 1.05 instead of |(0.3,1,0.2)| = 1.0630, leaving |BAND_N| = 1.0124 —
// see the header note. Every (1.0 - bd) below is additionally clamped
// at 0 so a pole can never produce a negative pow() base again.)
const vec3 BAND_N = vec3(0.28222, 0.94072, 0.18814);

// The giant passing nebula (Phase 2.2): a ~10-minute cycle; the cloud
// grows in over the first third, dominates the middle, then recedes.
const float GIANT_PERIOD = 600.0;

// Giant comet path (direction space, linearised). Deterministic so the
// screenshot harness can aim at the head: s = start dir, v = travel dir.
const vec3 COMET_S = vec3(-0.62, 0.38, -0.68);
const vec3 COMET_V = vec3(0.85, -0.30, 0.35);
const float COMET_LEN = 1.7;      // Long travel across the sky.
const float COMET_PERIOD = 100.0; // Seconds between visits (Issue #50: slower, rarer).
const float COMET_DUR = 26.0;     // Seconds on screen per visit.

// Meteor slot 0 (also deterministic; the harness aims at this one).
const vec3 MET0_S = vec3(0.30, 0.62, -0.72);
const vec3 MET0_V = vec3(-0.85, -0.35, 0.15);
const float MET0_LEN = 0.55;
const float MET0_DUR = 3.6;  // Issue #50: unhurried, eased in and out.
const float MET0_PERIOD = 17.0;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
			mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

// Linear density data, never source_color. Longitude repeats across
// the seam. Clamp latitude to the outer texel centres at the poles.
uniform sampler2D nebula_density : filter_linear, repeat_enable;

vec2 sky_uv(vec3 d, float rows) {
	float lon = (d.x == 0.0 && d.z == 0.0) ? 0.0 : atan(d.z, d.x);
	float lat = asin(clamp(d.y, -1.0, 1.0));
	float half_row = 0.5 / rows;
	return vec2(0.5 + lon / TAU, clamp(0.5 + lat / PI, half_row, 1.0 - half_row));
}

vec2 cloud_fields(vec3 d) {
	vec2 uv = sky_uv(d, float(textureSize(nebula_density, 0).y));
	return texture(nebula_density, uv).rg;
}

// Phase 2.2 — the sky is not a still image. The cloud fields are sampled
// through a direction that sways by a few degrees on minute-scale
// periods (two slow rotations, ~9 min and ~4-6 min), so the nebula
// patterns churn and drift inside their anchored masks. Stars, galaxies
// and events are NOT drifted — only the clouds move.
vec3 sky_drift(vec3 d, float t) {
	float a = 0.055 * sin(t * 0.01164) + 0.035 * sin(t * 0.02696 + 1.3);
	float ca = cos(a);
	float sa = sin(a);
	vec3 r = vec3(ca * d.x + sa * d.z, d.y, -sa * d.x + ca * d.z);
	float b = 0.040 * sin(t * 0.01666 + 0.6);
	float cb = cos(b);
	float sb = sin(b);
	return vec3(r.x, cb * r.y - sb * r.z, sb * r.y + cb * r.z);
}

// Small slow wander for a nebula blob's centre (amplitude ~0.05 in
// direction space, periods ~8-15 min, per-blob phase).
vec3 wander(float t, float s1, float s2, float ph) {
	return vec3(sin(t * s1 + ph), sin(t * s2 + ph * 1.7), 0.0) * 0.05;
}

// Real stellar colour temperatures (Phase 2.3): u is a per-star hash
// walked through the spectral stops — deep red, orange, warm yellow,
// neutral white, blue-white, deep blue. The stops are weighted so
// whites/yellows dominate and the red and blue ends stay minorities,
// like a real star field — but reds are genuinely there (the old
// blue-white<->warm ramp, washed 30% toward white, read as all-white).
// The pure endpoint colours occur only at exactly u = 0 / u = 1, so
// in practice stars grade toward deep red / deep blue rather than
// sitting on them.
vec3 star_tint(float u) {
	vec3 c = mix(vec3(1.0, 0.34, 0.13), vec3(1.0, 0.60, 0.30), smoothstep(0.0, 0.14, u));
	c = mix(c, vec3(1.0, 0.83, 0.55), smoothstep(0.14, 0.34, u));
	c = mix(c, vec3(1.0, 0.97, 0.92), smoothstep(0.34, 0.58, u));
	c = mix(c, vec3(0.80, 0.88, 1.0), smoothstep(0.80, 0.92, u));
	c = mix(c, vec3(0.62, 0.75, 1.0), smoothstep(0.92, 1.0, u));
	return c;
}

vec3 star_layer(vec3 d, float scale, float thresh, float gain, float size) {
	vec3 p = d * scale;
	vec3 id = floor(p);
	float h = hash13(id);
	vec3 center = id + 0.5 + (vec3(hash13(id + 11.0), hash13(id + 23.0), hash13(id + 37.0)) - 0.5) * 0.62;
	float dist = length(p - center);
	float core = smoothstep(size, 0.0, dist);
	// Brightness variety: most stars dim, a few strong. Static — no twinkle.
	float b = 0.25 + 1.7 * pow(hash13(id + 5.0), 3.0);
	// Colour temperature from the spectral ramp (Phase 2.3).
	vec3 tint = star_tint(hash13(id + 7.0));
	return tint * core * step(thresh, h) * b * gain;
}

// Sparse bright stars with a soft glow halo (the "hero" stars of v4).
vec3 bright_stars(vec3 d) {
	vec3 p = d * 8.0;
	vec3 id = floor(p);
	float h = hash13(id + 3.0);
	if (h < 0.90) {
		return vec3(0.0);
	}
	vec3 c = id + 0.5 + (vec3(hash13(id + 1.0), hash13(id + 2.0), hash13(id + 4.0)) - 0.5) * 0.4;
	float dist = length(p - c);
	float core = smoothstep(0.14, 0.0, dist) * 1.7;
	float glow = pow(smoothstep(0.62, 0.0, dist), 3.0) * 0.45;
	// Hero stars draw from the same spectral ramp (Phase 2.3), so a
	// few of the bright ones are properly orange or red.
	vec3 tint = star_tint(hash13(id + 9.0));
	return tint * (core + glow);
}

// One close nebula cloud: a soft directional mask filled with the shared
// cloud field, coloured deep at the edges and bright in the dense heart.
vec3 nebula_blob(vec3 d, vec3 center, vec3 deep, vec3 bright, float power, float field, float gain) {
	float m = pow(max(dot(d, normalize(center)), 0.0), power);
	float dens = smoothstep(0.50, 0.92, field) * m;
	vec3 col = mix(deep, bright, smoothstep(0.10, 0.95, field));
	// A brighter heart where the cloud is densest, so it feels near/solid.
	col += bright * smoothstep(0.78, 1.05, field) * m * 0.55;
	return col * dens * gain;
}

// The close-nebula sky: several big destination clouds + the galaxy band
// rebuilt from the same fields (soft, broken, no single bright streak).
// Phase 2.2: each blob's centre wanders slowly (see wander()).
vec3 nebulae(vec3 d, float f1, float f2, float t) {
	vec3 col = vec3(0.0);
	// Big teal-green cloud, upper left — the nearest-feeling
	// destination. OIII teal-green, the classic emission-nebula hue.
	col += nebula_blob(d, vec3(-0.45, 0.30, -0.84) + wander(t, 0.0113, 0.0071, 0.0), vec3(0.02, 0.20, 0.28), vec3(0.25, 0.85, 0.85), 3.0, f1, 0.85);
	// Magenta cloud, right.
	col += nebula_blob(d, vec3(0.55, 0.12, -0.82) + wander(t, 0.0091, 0.0127, 2.1), vec3(0.16, 0.05, 0.30), vec3(0.78, 0.36, 0.98), 3.5, f2, 0.80);
	// Red cloud, far left and low — H-alpha red (Phase 2.3; this was
	// a pale rose before the colour-variation pass).
	col += nebula_blob(d, vec3(-0.78, -0.22, -0.57) + wander(t, 0.0079, 0.0103, 4.2), vec3(0.34, 0.05, 0.05), vec3(1.0, 0.36, 0.22), 5.0, f2, 0.85);
	// Blue/indigo cloud, below centre.
	col += nebula_blob(d, vec3(0.08, -0.48, -0.87) + wander(t, 0.0127, 0.0083, 1.3), vec3(0.03, 0.08, 0.30), vec3(0.30, 0.50, 1.0), 3.0, f1, 0.80);
	// Small warm amber accent, upper right — a warm place to want to visit.
	col += nebula_blob(d, vec3(0.38, 0.58, -0.73) + wander(t, 0.0103, 0.0119, 5.0), vec3(0.28, 0.12, 0.02), vec3(1.0, 0.62, 0.25), 7.0, f1, 0.65);
	// Small pink-magenta cloud, upper centre (Phase 2.3) — keeps a
	// rose-family presence now that the far-left cloud went true red.
	// One extra blob on the already-computed field: a pow + mixes,
	// no new noise, so the fragment cost order is unchanged.
	col += nebula_blob(d, vec3(0.05, 0.62, -0.79) + wander(t, 0.0089, 0.0131, 3.3), vec3(0.20, 0.04, 0.20), vec3(0.95, 0.50, 0.85), 6.0, f2, 0.60);
	// Deep blue backdrop glow straight ahead, so the middle never empties.
	col += nebula_blob(d, vec3(0.0, 0.05, -1.0), vec3(0.02, 0.05, 0.20), vec3(0.15, 0.30, 0.70), 1.6, f2, 0.60);

	// Galaxy band: same cloud fields, wider and softer than before, with
	// only a whisper of the old warm core — a cloud river, not a streak.
	float bd = abs(dot(d, BAND_N));
	float band = pow(max(1.0 - bd, 0.0), 4.0);
	float density = smoothstep(0.42, 0.90, f1) * (0.45 + 0.55 * f2);
	vec3 band_col = mix(vec3(0.10, 0.16, 0.44), vec3(0.38, 0.18, 0.52), smoothstep(0.3, 0.9, f2));
	band_col = mix(band_col, vec3(0.10, 0.36, 0.48), smoothstep(0.62, 0.95, f1) * 0.5);
	col += band_col * band * density * 0.55;
	col += vec3(0.95, 0.82, 0.62) * pow(max(1.0 - bd, 0.0), 26.0) * (0.30 + 0.70 * density) * 0.22;
	col += vec3(0.16, 0.20, 0.42) * pow(max(1.0 - bd, 0.0), 2.0) * 0.25;
	return col;
}

// The giant passing nebula (Phase 2.2): once per GIANT_PERIOD the whole
// inner sky gets a visitor — a cloud so close and so large that at its
// peak it fills about half the sky, hangs there dominating the view,
// then slowly recedes and is gone. The envelope is in minutes, not
// seconds: grow p in [0.06, 0.30], dominate [0.30, 0.60], leave
// [0.60, 0.92]. "Size" is the blob's angular power: at peak the power
// drops toward 1, so the mask opens up to a hemisphere-scale cloud,
// still broken into wisps by the shared field so it never reads as a
// flat disc. The centre also slides sideways a little as it passes.
vec3 giant_nebula(vec3 d, float f2, float t) {
	float p = fract(t / GIANT_PERIOD);
	float e = smoothstep(0.06, 0.30, p) * (1.0 - smoothstep(0.60, 0.92, p));
	if (e <= 0.001) {
		return vec3(0.0);
	}
	vec3 c = normalize(vec3(-0.16, 0.20, -0.966) + vec3(0.16 * (p - 0.48), 0.05 * sin(p * 6.2831 + 1.2), 0.0));
	float power = mix(7.0, 1.12, e);
	float m = pow(max(dot(d, c), 0.0), power);
	float dens = smoothstep(0.42, 0.90, f2) * m;
	// Phase 2.3: the giant takes its own hue — an emerald OIII green
	// (it was violet-blue with a rose heart, same family as the
	// resident clouds), so its arrival re-colours half the sky.
	vec3 col = mix(vec3(0.02, 0.20, 0.13), vec3(0.30, 0.90, 0.62), smoothstep(0.10, 0.95, f2));
	// A warm amber heart where the cloud is densest.
	col += vec3(0.95, 0.70, 0.35) * smoothstep(0.75, 1.0, f2) * m * 0.35;
	return col * dens * (0.95 * e);
}

// One shooting star: a bright head with a short fading trail, travelling
// the linearised path s -> s + v*len over `dur` seconds, repeating every
// `period` seconds (offset `off`). Pure direction math — no particles.
vec3 meteor(vec3 d, float t, vec3 s_raw, vec3 v_raw, float len, float dur, float period, float off, float width, float bright) {
	float lt = mod(t + off, period);
	if (lt > dur) {
		return vec3(0.0);
	}
	vec3 s = normalize(s_raw);
	vec3 v = normalize(v_raw - s * dot(v_raw, s));
	float prog = lt / dur;
	float uh = prog * len;
	float u = clamp(dot(d - s, v), 0.0, uh);
	// Path points are normalised back onto the sphere — distances are
	// measured against unit EYEDIR, so an unnormalised point would sit
	// "above" the sky and the gaussian would never reach it.
	vec3 pt = normalize(s + v * u);
	float dist = length(d - pt);
	float behind = uh - u;
	float lat = exp(-dist * dist / (width * width));
	float trail = exp(-behind * (3.0 / len));
	float env = sin(3.14159 * prog); // Fade in/out over the flight.
	env = env * env;                 // Squared: eased, no visible onset.
	float hd = length(d - normalize(s + v * uh));
	float head = exp(-hd * hd / (width * width * 4.0)) * 1.6;
	return vec3(0.82, 0.92, 1.0) * (lat * trail * 0.75 + head) * env * bright;
}

vec3 meteors(vec3 d, float t) {
	vec3 col = vec3(0.0);
	col += meteor(d, t, MET0_S, MET0_V, MET0_LEN, MET0_DUR, MET0_PERIOD, 0.0, 0.0045, 1.20);
	col += meteor(d, t, vec3(-0.55, 0.45, -0.70), vec3(0.75, -0.50, 0.10), 0.50, 3.2, 21.0, 6.1, 0.0040, 1.00);
	col += meteor(d, t, vec3(0.05, 0.15, -0.99), vec3(-0.40, -0.85, 0.05), 0.62, 4.0, 25.0, 13.7, 0.0050, 0.90);
	col += meteor(d, t, vec3(-0.15, 0.75, -0.65), vec3(0.90, 0.15, -0.20), 0.48, 3.0, 19.0, 2.8, 0.0038, 1.10);
	return col;
}

// The giant comet: an implausibly large glowing head dragging a long,
// widening tail across the whole inner sky, then gone for a while.
vec3 comet(vec3 d, float t) {
	float p;
	if (comet_progress_override >= 0.0) {
		p = comet_progress_override;
	} else {
		float lt = mod(t, COMET_PERIOD);
		if (lt > COMET_DUR) {
			return vec3(0.0);
		}
		p = lt / COMET_DUR;
	}
	vec3 s = normalize(COMET_S);
	vec3 v = normalize(COMET_V - s * dot(COMET_V, s));
	float uh = p * COMET_LEN;
	vec3 head_pos = normalize(s + v * uh); // On the sphere, like EYEDIR.
	float u = clamp(dot(d - s, v), 0.0, uh);
	vec3 pt = normalize(s + v * u);
	float dist = length(d - pt);
	float behind = uh - u;
	// Tail widens and thins with distance behind the head.
	float w = 0.012 + behind * 0.055;
	float tail = exp(-dist * dist / (w * w)) * exp(-behind * 1.25);
	// Head: tight bright core + broad halo.
	float hd = length(d - head_pos);
	float head = exp(-hd * hd / 0.0009) * 1.7 + exp(-hd * hd / 0.0081) * 0.55;
	float env = smoothstep(0.0, 0.12, p) * (1.0 - smoothstep(0.68, 1.0, p));
	vec3 tail_col = mix(vec3(0.35, 0.75, 1.0), vec3(0.10, 0.25, 0.65), clamp(behind / COMET_LEN, 0.0, 1.0));
	return (tail_col * tail * 1.15 + vec3(0.90, 0.97, 1.0) * head) * env;
}

// One shaped spiral galaxy. The disc is a true 3D plane through the
// galaxy's centre direction, and the view direction is projected through
// that plane (gnomonic projection in disc-local coordinates), so the
// SAME galaxy reads face-on, tilted or edge-on purely from its disc
// normal vs. its centre direction — no sprites, no textures. Inside the
// disc: a logarithmic two-arm spiral, a warm compact core, dust lanes
// darkening just off the arms (plus an optional mid-plane lane for
// inclined discs), and static star speckle concentrated in the arms.
// A round bulge is added in plain tangent projection so the centre
// stays round even edge-on. Cost: an angular gate rejects almost every
// pixel before any noise is sampled; the speckle noise runs only inside
// the disc's radius.
vec3 galaxy(vec3 d, vec3 center, vec3 normal, float radius, float twist,
		vec3 core_col, vec3 arm_col, float gain, float lane, float seed) {
	vec3 c = normalize(center);
	vec3 n = normalize(normal);
	float dc = dot(d, c);
	// Angular gate — also kills the gnomonic antipode ghost.
	float gate = smoothstep(cos(3.0 * atan(radius)), cos(2.0 * atan(radius)), dc);
	if (gate <= 0.001) {
		return vec3(0.0);
	}
	// Disc frame: a/b span the disc plane.
	vec3 a = abs(n.y) > 0.99 ? vec3(1.0, 0.0, 0.0) : normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec3 b = cross(n, a);
	// View direction and centre, in disc-local coordinates.
	vec3 l = vec3(dot(d, a), dot(d, b), dot(d, n));
	vec3 cl = vec3(dot(c, a), dot(c, b), dot(c, n));
	float lz = l.z >= 0.0 ? max(l.z, 0.05) : min(l.z, -0.05);
	vec2 uv = vec2(cl.z * l.x / lz - cl.x, cl.z * l.y / lz - cl.y) / radius;
	float r = length(uv);
	vec3 col = vec3(0.0);
	if (r < 1.45) {
		float theta = atan(uv.y, uv.x);
		float sp = theta + twist * log(r + 0.045);
		float arm = pow(0.5 + 0.5 * cos(2.0 * sp), 2.6);
		float dust = pow(0.5 + 0.5 * cos(2.0 * sp + 1.05), 3.0);
		float dust_fac = 1.0 - 0.50 * dust * smoothstep(0.06, 0.28, r) * (1.0 - smoothstep(0.45, 0.85, r));
		// Mid-plane dust lane (inclined discs only; lane = 0 face-on).
		dust_fac *= 1.0 - lane * 0.55 * exp(-uv.y * uv.y * 60.0) * smoothstep(0.10, 0.35, r) * (1.0 - smoothstep(0.55, 0.95, r));
		float disk = exp(-r * 2.4) * (1.0 - smoothstep(0.80, 1.25, r));
		float spiral = mix(0.26, 1.55, arm);
		col += arm_col * disk * spiral * dust_fac;
		// Compact warm core + inner glow, in the disc plane. Kept
		// restrained so the core does not blow out over the arms.
		col += core_col * (exp(-r * r * 26.0) * 0.85 + exp(-r * r * 6.0) * 0.40);
		// Static star speckle concentrated in the arms (no twinkle).
		float speck = vnoise(vec3(uv * 16.0, seed * 23.0));
		col += vec3(0.90, 0.95, 1.0) * smoothstep(0.72, 0.95, speck) * arm * disk * 1.1;
	}
	// Round central bulge: plain tangent projection, so it stays round
	// even when the disc itself is edge-on.
	vec3 rel = d - c * dc;
	float rb = length(rel) / (radius * 0.42);
	col += core_col * exp(-rb * rb * 2.6) * 0.22;
	return col * gate * gain;
}

// The shaped galaxies of the inner sky: one hero face-on spiral, an
// Andromeda-like tilt, an edge-on streak, and two smaller companions —
// all inside the inner half, so the outer half only ever sees them as
// the dim mirrored echo.
vec3 galaxies(vec3 d) {
	vec3 col = vec3(0.0);
	vec3 warm_core = vec3(1.0, 0.84, 0.60);
	// G1 — hero grand-design spiral, near face-on (8 deg), upper centre-left.
	col += galaxy(d, vec3(-0.181, 0.341, -0.923), vec3(-0.315, 0.338, -0.887), 0.34, 5.2,
			warm_core, vec3(0.55, 0.68, 1.00), 1.15, 0.0, 1.0);
	// G2 — Andromeda-like, tilted 68 deg, right.
	col += galaxy(d, vec3(0.557, 0.223, -0.800), vec3(-0.482, 0.602, -0.636), 0.30, 4.2,
			warm_core, vec3(0.66, 0.70, 0.98), 1.00, 0.5, 2.0);
	// G3 — edge-on (84 deg) streak with a strong mid-plane lane, lower left.
	col += galaxy(d, vec3(-0.610, -0.305, -0.732), vec3(-0.674, -0.432, 0.599), 0.27, 3.4,
			warm_core, vec3(0.58, 0.66, 0.95), 0.95, 1.0, 3.0);
	// G4 — small face-on spiral (15 deg), high right.
	col += galaxy(d, vec3(0.282, 0.745, -0.604), vec3(0.116, 0.882, -0.457), 0.15, 6.0,
			warm_core, vec3(0.60, 0.72, 1.00), 0.80, 0.0, 4.0);
	// G5 — small tilted spiral (50 deg), lower centre.
	col += galaxy(d, vec3(-0.284, -0.527, -0.801), vec3(0.062, 0.225, -0.972), 0.17, 4.8,
			warm_core, vec3(0.62, 0.68, 0.96), 0.85, 0.35, 5.0);
	return col;
}

// Shared with the offline echo baker. The inner sky keeps its exact
// procedural point profiles and original summation order.
vec3 add_stars(vec3 d, vec3 col) {
	float bd = abs(dot(d, BAND_N));
	float band_boost = 0.7 + 1.5 * pow(max(1.0 - bd, 0.0), 4.0); // Denser near the band.
	col += star_layer(d, 20.0, 0.88, 1.15, 0.30) * band_boost;
	col += star_layer(d, 46.0, 0.93, 0.85, 0.24) * band_boost;
	col += star_layer(d, 95.0, 0.90, 0.55, 0.18) * (0.5 + 1.6 * pow(max(1.0 - bd, 0.0), 6.0)); // Milky micro-stars.
	col += bright_stars(d);
	return col;
}

uniform sampler2D outer_stars : filter_linear, repeat_enable;

vec3 starfield(vec3 d, float t, float wash_gain, bool echo) {
	// Phase 2.2: the cloud fields drift (see sky_drift) — only the
	// nebulae move; the star layers below stay fixed to d.
	vec3 nd = sky_drift(d, t);
	vec2 fields = cloud_fields(nd);
	float f1 = fields.r;
	float f2 = fields.g;
	// Reuse the two drifting fields for the indigo wash.
	float wash = mix(f1, f2, 0.7);
	vec3 col = mix(vec3(0.05, 0.06, 0.16), vec3(0.14, 0.06, 0.22), wash)
		* smoothstep(0.45, 0.9, wash) * 0.5 * wash_gain;
	if (!echo) {
		col = add_stars(d, col);
	}
	col += nebulae(d, f1, f2, t);
	col += giant_nebula(d, f2, t);
	if (echo) {
		// The static star layers and galaxies share one linear RGB map.
		vec2 uv = sky_uv(d, float(textureSize(outer_stars, 0).y));
		col += 4.0 * texture(outer_stars, uv).rgb;
	} else {
		col += galaxies(d);
	}
	col += meteors(d, t);
	col += comet(d, t);
	return col;
}

vec3 visible_sky(vec3 d) {
	float innerness = dot(d, normalize(inner_direction));
	float t = meteor_time_override >= 0.0 ? meteor_time_override : TIME;

	vec3 base_inner = mix(vec3(0.014, 0.024, 0.070), vec3(0.040, 0.066, 0.155), clamp(d.y * 0.5 + 0.5, 0.0, 1.0));
	// Each hemisphere is only evaluated where it is visible (the other one
	// is multiplied by 0 by the final mix), instead of both everywhere.
	float edge = smoothstep(-0.02, 0.02, innerness);
	vec3 inner_col = vec3(0.0);
	if (edge > 0.0) {
		inner_col = base_inner + starfield(d, t, 1.0, false);
	}

	// Outer: near-black, plus the mirror-echo of the inner sky
	// (vertically flipped, dimmed, slowly wavering — events echo too).
	vec3 md = d;
	md.y = -md.y;
	md.x += sin(TIME * 0.15 + d.y * 14.0) * 0.012;
	md.z += cos(TIME * 0.11 + d.x * 12.0) * 0.012;
	vec3 outer_col = vec3(0.001, 0.0015, 0.005);
	if (edge < 1.0) {
		outer_col += (base_inner * 0.4 + starfield(normalize(md), t, 0.4, true)) * 0.15;
	}

	// Roll off bright overlaps without changing indigo shadows or hue.
	vec3 rgb = mix(outer_col, inner_col, edge);
	float peak = max(rgb.r, max(rgb.g, rgb.b));
	float excess = max(peak - 0.65, 0.0);
	return rgb * (1.0 - excess * excess / ((0.35 + excess) * max(peak, 0.65)));
}

void sky() {
	// main.gd uses flat ambient light and disables environment reflections.
	if (AT_CUBEMAP_PASS) {
		COLOR = vec3(0.0);
	} else {
		COLOR = visible_sky(EYEDIR);
	}
}
