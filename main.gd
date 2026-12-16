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

## One configuration, fastest possible, on every device (Issue #30): the 3D
## view renders at 0.6x resolution (the HUD / UI stay native), and the sky's
## radiance cubemap is the smallest size. The sky shader uses TIME, so Godot
## re-renders that cubemap every frame, but nothing reads it (flat ambient
## colour, the toon/visor shaders do not reflect), so shrinking it costs no
## visible change.
const SCALE_3D := 0.6
const SKY_RADIANCE_SIZE := Sky.RADIANCE_SIZE_32

var _asteroid: Node3D
var _player: CharacterBody3D
var _hud: CanvasLayer
var _uchumushi: Node3D


func _ready() -> void:
	get_viewport().scaling_3d_scale = SCALE_3D
	_build_environment()
	_asteroid = AsteroidScript.new()
	add_child(_asteroid)

	_player = PlayerScript.new()
	_player.position = Vector3(10.5, 2.0, 0.0)
	add_child(_player)
	_player.set("asteroid", _asteroid)

	# 宇虫: the glowing-mote cloud lives around the player (see _process).
	_uchumushi = UchumushiScript.new()
	_uchumushi.position = _player.position
	add_child(_uchumushi)
	_player.set("uchumushi", _uchumushi)
	_player.connect("tool_used", _on_tool_used)

	_hud = HudScript.new()
	add_child(_hud)
	_hud.call("bind", _player, _asteroid)

	# Settings gear + popup (above the HUD; owns input while open).
	add_child(SettingsUiScript.new())

	print("Cosmo Skirt: main scene ready")


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	mat.shader = SkyShader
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
	var mode := "状態: 地面モード（透明な地面を歩行中）" if _player.get("in_gravity") else "状態: 漂い中（無重力）"
	_hud.call("set_mode", mode)


## Tool stub (Issue #1): the two-finger swipe fired a hand's tool.
## Real tools arrive with Issue #9; for now just report it.
func _on_tool_used(hand: String) -> void:
	var label := "右手" if hand == "right" else "左手"
	_hud.call("set_status", label + "の道具を使った（仮）— 道具の中身は Issue #9 で実装")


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
