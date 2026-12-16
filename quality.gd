extends RefCounted
## Quality tiers (Issue #28).
##
## "high" is the original look and what every desktop gets. "low" is for
## phones / tablets (touch-primary devices) and only lowers the 3D render
## resolution; nothing else about the picture changes. Force a tier with
## the URL parameter `?quality=low` or `?quality=high`.
##
## The sky radiance cubemap size is NOT tiered: the sky shader uses TIME, so
## Godot re-renders its radiance cubemap every frame, but nothing here reads
## it (ambient is a flat colour, the toon/visor shaders do not reflect), so
## the smallest size is used everywhere with no visible change.

## Where the tier is decided (one place). Auto mode: low when the browser is
## a phone/tablet (Android / iOS web feature) or its primary pointer is
## coarse (touch). Touch laptops keep a fine primary pointer, so stay high.
const URL_PARAM := "quality"
const AUTO_LOW_FEATURES := ["web_android", "web_ios"]
const COARSE_POINTER_JS := "window.matchMedia('(pointer: coarse)').matches"

## Low tier: 3D render scale (UI/HUD stays native resolution).
const LOW_3D_SCALE := 0.6

## Sky radiance cubemap size, all tiers (see header).
const SKY_RADIANCE_SIZE := Sky.RADIANCE_SIZE_32


static func is_low() -> bool:
	if not OS.has_feature("web"):
		return false
	var forced = JavaScriptBridge.eval(
		"(new URLSearchParams(window.location.search)).get('%s')" % URL_PARAM)
	if forced == "low":
		return true
	if forced == "high":
		return false
	for f in AUTO_LOW_FEATURES:
		if OS.has_feature(f):
			return true
	return JavaScriptBridge.eval(COARSE_POINTER_JS) == true


static func apply(viewport: Viewport) -> bool:
	var low := is_low()
	if low:
		viewport.scaling_3d_scale = LOW_3D_SCALE
	print("Cosmo Skirt: quality ", "low" if low else "high")
	return low
