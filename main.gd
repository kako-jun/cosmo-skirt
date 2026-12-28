extends Node3D
## Cosmo Skirt — Phase 1 prototype entry point.
##
## Builds the whole scene from code: the half-star sky (sky.gdshader), one
## CSG-carved asteroid with Galaxy-style gravity, the drifting/walking
## player (TPS default, V for FPS), and the ecosystem HUD
## (moss -> air -> potato -> gas -> move the rock).
##
## Ecosystem keys: E = seed moss, F = plant potato, G = burn gas.

const AsteroidScript := preload("res://asteroid.gd")
const PlayerScript := preload("res://player.gd")
const HudScript := preload("res://hud.gd")
const UchumushiScript := preload("res://uchumushi.gd")
const SkyShader := preload("res://sky.gdshader")
const Settings := preload("res://settings.gd")
const SettingsUiScript := preload("res://settings_ui.gd")
const HandToolUiScript := preload("res://hand_tool_ui.gd")
const HandTools := preload("res://hand_tools.gd")
const SfTool := preload("res://sf_tool.gd")

## One configuration, fastest possible, on every device (Issue #30): the 3D
## view renders at 0.6x resolution (the HUD / UI stay native), and the sky's
## radiance cubemap is the smallest size. The sky shader uses TIME, so Godot
## re-renders that cubemap every frame, but nothing reads it (flat ambient
## colour, the toon/visor shaders do not reflect), so shrinking it costs no
## visible change.
const SCALE_3D := 0.6
const SKY_RADIANCE_SIZE := Sky.RADIANCE_SIZE_32

## UI scale (Issue #33): the HUD and the settings UI are laid out in "UI
## units". The window's content scale factor maps one unit to dpr physical
## pixels (one CSS pixel on the web), so a 15-unit label is as big as 15 CSS
## px on every device, instead of 15 physical px (5 CSS px on a dpr-3 phone).
## The factor is capped so the SHORT side is never fewer than UI_MIN_SHORT
## units (the HUD blocks need that much room); a dpr-1 desktop stays at 1.0.
## Independent of SCALE_3D, which only scales the 3D render.
const UI_MIN_SHORT := 360.0

var _win: Window
var _asteroid: Node3D
var _player: CharacterBody3D
var _hud: CanvasLayer
var _uchumushi: Node3D
var _hand_ui: CanvasLayer


func _ready() -> void:
	get_viewport().scaling_3d_scale = SCALE_3D
	_win = get_window()
	_win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	_win.content_scale_size = Vector2i.ZERO  # Factor only; no base size.
	_win.size_changed.connect(_apply_ui_scale)
	_apply_ui_scale()
	# The window size may not be final during _ready (the web canvas is
	# resized right after start): apply once more after the first frame.
	_apply_ui_scale.call_deferred()
	_build_environment()
	_asteroid = AsteroidScript.new()
	add_child(_asteroid)

	_player = PlayerScript.new()
	_player.position = Vector3(10.5, 2.0, 0.0)
	add_child(_player)
	_player.set("asteroid", _asteroid)
	_player.call("initialize_spawn_view")

	# 宇虫: the glowing-mote cloud lives around the player (see _process).
	_uchumushi = UchumushiScript.new()
	_uchumushi.position = _player.position
	add_child(_uchumushi)
	_player.set("uchumushi", _uchumushi)
	_player.connect("tool_used", _on_tool_used)

	_hud = HudScript.new()
	add_child(_hud)
	_hud.call("bind", _player, _asteroid)

	# Hand-tool icons + ring command (Issue #9).
	_hand_ui = HandToolUiScript.new()
	add_child(_hand_ui)
	_hand_ui.connect("tool_changed", _on_tool_changed)

	# Settings gear + popup (above the HUD; owns input while open).
	add_child(SettingsUiScript.new())

	print("Cosmo Skirt: main scene ready")


func _apply_ui_scale() -> void:
	var win := _win
	var short := float(mini(win.size.x, win.size.y))
	var dpr := maxf(DisplayServer.screen_get_scale(), 1.0)
	var f := maxf(minf(dpr, short / UI_MIN_SHORT), 1.0)
	if not is_equal_approx(win.content_scale_factor, f):
		win.content_scale_factor = f


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	mat.shader = SkyShader
	mat.set_shader_parameter("nebula_density", preload("res://nebula_density.png"))
	mat.set_shader_parameter("outer_stars", preload("res://outer_stars.png"))
	sky.sky_material = mat
	sky.radiance_size = SKY_RADIANCE_SIZE
	env.sky = sky
	# Nothing reads the sky reflection (see SKY_RADIANCE_SIZE), so do not
	# sample/maintain it at all.
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.40, 0.62)
	env.ambient_light_energy = 0.55
	we.environment = env
	add_child(we)

	# Key light: slightly warm, a touch stronger so the toon bands have a
	# clear lit side (Phase 1.6 lighting pass).
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -50, 0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.25
	sun.shadow_enabled = false
	add_child(sun)

	# Fill: soft blue light from the star side (-Z, the "inner" sky), so
	# shadow sides lean cosmic blue instead of going flat black.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(10, 180, 0)
	fill.light_color = Color(0.45, 0.60, 1.0)
	fill.light_energy = 0.35
	fill.shadow_enabled = false
	add_child(fill)


func _process(_delta: float) -> void:
	# Keep the 宇虫 cloud centred on the player (position only — the
	# cloud must not swirl when the view turns).
	_uchumushi.global_position = _player.global_position
	_hud.call("set_stats", _asteroid.get("air"), _asteroid.get("gas"))
	var mode := "状態: 地面モード（歩行中）" if _player.get("in_gravity") else "状態: 漂い中（無重力）"
	_hud.call("set_mode", mode)


## A hand's tool was used (two-finger swipe, Issue #1). The tools have no
## function yet; just report which one.
func _on_tool_used(hand: String) -> void:
	_hud.call("set_status", _hand_label(hand) + "の" + SfTool.tool_name(HandTools.tool_of(hand)) + "を使った（仮）。")


## The ring command changed what a hand holds (Issue #9).
func _on_tool_changed(hand: String, idx: int) -> void:
	_hud.call("set_status", _hand_label(hand) + "を" + SfTool.tool_name(idx) + "に持ち替えた。")


func _hand_label(hand: String) -> String:
	return "右手" if hand == "right" else "左手"


func _unhandled_input(event: InputEvent) -> void:
	if Settings.ui_open:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			match k.keycode:
				KEY_E:
					_hud.call("set_status", _asteroid.call("seed_moss"))
				KEY_F:
					_hud.call("set_status", _asteroid.call("plant_potato"))
				KEY_G:
					_hud.call("set_status", _asteroid.call("burn_gas"))
