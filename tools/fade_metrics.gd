extends SceneTree
## Issue #50 evidence: one 宇虫 mote's brightness (alpha) over its life, old
## vs new, and the largest change between two consecutive 60 fps frames.
## Run: godot --headless --script tools/fade_metrics.gd   (prints CSV + summary)

const Uchumushi := preload("res://uchumushi.gd")
const FPS := 60.0


# Old ramp (before Issue #50): 7 s life, linear stops.
func _old_alpha(u: float) -> float:
	var o := [0.0, 0.22, 0.52, 0.78, 1.0]
	var a := [0.0, 0.95, 0.5, 0.9, 0.0]
	for i in 4:
		if u <= o[i + 1]:
			return lerpf(a[i], a[i + 1], (u - o[i]) / (o[i + 1] - o[i]))
	return 0.0


func _init() -> void:
	var rows := ["t_s_old,alpha_old,t_s_new,alpha_new"]
	var max_old := 0.0
	var max_new := 0.0
	var n_old := int(7.0 * FPS)
	var n_new := int(Uchumushi.LIFETIME * FPS)
	for i in range(1, maxi(n_old, n_new) + 1):
		var row := ["", "", "", ""]
		if i <= n_old:
			var d := absf(_old_alpha(float(i) / n_old) - _old_alpha(float(i - 1) / n_old))
			max_old = maxf(max_old, d)
			row[0] = "%.4f" % (i / FPS)
			row[1] = "%.4f" % _old_alpha(float(i) / n_old)
		if i <= n_new:
			var d := absf(Uchumushi.mote_alpha(float(i) / n_new) - Uchumushi.mote_alpha(float(i - 1) / n_new))
			max_new = maxf(max_new, d)
			row[2] = "%.4f" % (i / FPS)
			row[3] = "%.4f" % Uchumushi.mote_alpha(float(i) / n_new)
		rows.append(",".join(row))
	var f := FileAccess.open(OS.get_environment("FADE_CSV") if OS.get_environment("FADE_CSV") != "" else "user://fade.csv", FileAccess.WRITE)
	f.store_string("\n".join(rows) + "\n")
	f.close()
	print("SUMMARY old: life=7.0s max_step_per_frame=%.5f  new: life=%.1fs max_step_per_frame=%.5f  ratio=%.1fx" % [
		max_old, Uchumushi.LIFETIME, max_new, max_old / max_new])
	var edge_old := _old_alpha(0.0)
	print("alpha at spawn/despawn: new=%.4f/%.4f" % [Uchumushi.mote_alpha(0.0), Uchumushi.mote_alpha(1.0)])
	print("burst: max_step=%.5f" % _burst_max())
	quit()


func _burst_max() -> float:
	var n := int(Uchumushi.BURST_LIFETIME * FPS)
	var m := 0.0
	for i in range(1, n + 1):
		m = maxf(m, absf(Uchumushi.burst_alpha(float(i) / n) - Uchumushi.burst_alpha(float(i - 1) / n)))
	return m
