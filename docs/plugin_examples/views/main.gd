extends StuntsPlugin
## Views example: a helicopter camera after the original's four on C, and a
## pass that darkens the window's corners while a race shows.

## Design choices: the camera's place behind and above the car, in scene
## units, and how dark the corners get.
const BEHIND := 6.0
const ABOVE := 14.0
const CORNERS := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float darkness = 0.6;

void fragment() {
	vec2 d = SCREEN_UV - vec2(0.5);
	COLOR = vec4(texture(screen, SCREEN_UV).rgb * (1.0 - darkness * dot(d, d)), 1.0);
}
"""


func _plugin_loaded() -> void:
	views.add_camera("helicopter.camera", {"label": "Helicopter", "place": _place})
	var shader := Shader.new()
	shader.code = CORNERS
	var material := ShaderMaterial.new()
	material.shader = shader
	views.add_pass("helicopter.corners", material, 0, "race")


## Behind the car's heading, whatever its pitch and roll.
func _place(frame: Dictionary) -> Transform3D:
	var car: Transform3D = frame["cars"][frame["followed"]]["transform"]
	var heading := Basis(Vector3.UP, car.basis.get_euler(EULER_ORDER_YXZ).y)
	var eye := car.origin + heading.z * BEHIND + Vector3(0, ABOVE, 0)
	return Transform3D(Basis.looking_at(car.origin - eye, Vector3.UP), eye)
