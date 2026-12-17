extends RefCounted
## Player settings (Issue #30): the camera-look inversions, persisted.
##
## There are deliberately no quality settings: the game always runs at its
## fastest configuration (see main.gd). Web builds keep the settings in the
## browser's localStorage (via JavaScriptBridge); other platforms use a
## ConfigFile under user://.

const STORAGE_KEY := "cosmo-skirt.settings"
const CFG_PATH := "user://settings.cfg"

## Camera look inversion. Default (false/false) = drag/move down looks down,
## right turns right.
static var invert_y := false
static var invert_x := false
## True while the settings popup is open: the game ignores look/move/key
## input so the popup owns the input.
static var ui_open := false
## Tick of the last real touch event (settings_ui.gd / hud.gd write it; the
## HUD uses it to tell a replayed touch-click from a real mouse).
static var last_touch_msec := -100000


## Multiplier applied to look deltas (-1 when inverted).
static func look_sign() -> Vector2:
	return Vector2(-1.0 if invert_x else 1.0, -1.0 if invert_y else 1.0)


## Only a real bool counts; anything else (e.g. the string "false") is the
## default, off.
static func _as_bool(v: Variant) -> bool:
	return v is bool and v


static func load_settings() -> void:
	if OS.has_feature("web"):
		var raw = JavaScriptBridge.eval(
			"(function(){try{return window.localStorage.getItem('%s')||''}catch(e){return ''}})()" % STORAGE_KEY)
		var parsed = JSON.parse_string(str(raw)) if str(raw) != "" else null
		if parsed is Dictionary:
			invert_y = _as_bool(parsed.get("invert_y", false))
			invert_x = _as_bool(parsed.get("invert_x", false))
	else:
		var cfg := ConfigFile.new()
		if cfg.load(CFG_PATH) == OK:
			invert_y = _as_bool(cfg.get_value("camera", "invert_y", false))
			invert_x = _as_bool(cfg.get_value("camera", "invert_x", false))


static func save_settings() -> void:
	if OS.has_feature("web"):
		var json := JSON.stringify({"invert_y": invert_y, "invert_x": invert_x})
		JavaScriptBridge.eval(
			"(function(){try{window.localStorage.setItem('%s','%s')}catch(e){}})()" % [STORAGE_KEY, json])
	else:
		var cfg := ConfigFile.new()
		cfg.set_value("camera", "invert_y", invert_y)
		cfg.set_value("camera", "invert_x", invert_x)
		cfg.save(CFG_PATH)
