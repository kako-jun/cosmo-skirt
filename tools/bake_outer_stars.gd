extends SceneTree
## Generate the dim echo's fixed stars with the actual game functions.
## Run in GL Compatibility with a display, see docs/world.md.

func _initialize() -> void:
	bake.call_deferred()


func bake() -> void:
	var source := FileAccess.get_file_as_string("res://sky.gdshader")
	var end := source.find("uniform sampler2D outer_stars")
	if end < 0:
		push_error("Cannot locate the end of the star functions")
		quit(1)
		return
	var shader := Shader.new()
	shader.code = source.left(end).replace("shader_type sky;", "shader_type canvas_item; render_mode unshaded, blend_disabled;") + """
void fragment() {
	float lon = (UV.x - 0.5) * TAU;
	float lat = (UV.y - 0.5) * PI;
	vec3 d = vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon));
	COLOR = vec4((add_stars(d, vec3(0.0)) + galaxies(d)) * 0.25, 1.0);
}
"""
	var viewport := SubViewport.new()
	viewport.size = Vector2i(2048, 1024)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var rect := ColorRect.new()
	var mat := ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat
	rect.size = viewport.size
	viewport.add_child(rect)
	for i in 4:
		await RenderingServer.frame_post_draw
	var img := viewport.get_texture().get_image()
	if img == null or img.is_invisible() or img.get_pixel(0, 0) == Color.WHITE or img.get_data().count(0) == 3 * img.get_width() * img.get_height():
		push_error("No sky data rendered")
		quit(1)
		return
	img.convert(Image.FORMAT_RGB8)
	quit(img.save_png("res://outer_stars.png"))
