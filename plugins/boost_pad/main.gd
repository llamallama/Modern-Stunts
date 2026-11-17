extends StuntsPlugin
## Boost Pad: a track piece that speeds up the cars driving over it. No flags or env vars.
##   boost_pad     stand-in 0x04 (straight road, north-south): its own drawing (a road with glowing
##                 arrows) and icon, its road a boost pad
##   boost_pad_ew  stand-in 0x05 (east-west): the same turned
## How the race knows a car is on a pad: the piece's point callable runs for every probe of build_track_object
## on its tiles, but it is not told whose probe it is, so wheel_pass is wrapped to say which car is
## probing (_probing, only while the original runs). A wheel on a pad's road marks that car
## (CarSim.data_of, kept by the state copies); its next update_car_speed (wrapped) takes the mark and,
## on the ground and not crashed, adds the Boost option's mph to its speed, up to MAX_SPEED. So each
## tick a car spends on a pad it gains Boost mph, either way along the road, the opponent too.
## The Boost option is a race option: the .TRX records the value a track was saved with, its races
## and their replays use that one (get_option). Deterministic: integers, the race's own state.

const PIECE := "boost_pad"
const PIECE_EW := "boost_pad_ew"
## speed2 units per mph (update_car_speed: 0x40 is a quarter mph); the boost stops at 240 mph.
const MPH := 0x100
const MAX_SPEED := 0xF000
## The arrows' colour.
const GLOW := Color(1.0, 0.62, 0.1)

## The car whose wheel probes the track now (wheel_pass), null between them. Not race state: set
## and cleared within one call.
var _probing: CarSim = null
## Not race state: boosts given (a headless check reads it).
var boosts := 0


func _plugin_loaded() -> void:
	var icon := _icon()
	add_piece(PIECE, {"stand_in": 0x04, "label": "Boost Pad", "icon": icon, "model": _model, "point": _on_pad})
	add_piece(PIECE_EW, {"stand_in": 0x05, "label": "Boost Pad", "icon": _turned(icon), "model": _model, "point": _on_pad})
	wrap_routine("wheel_pass", _wheel_pass)
	wrap_routine("update_car_speed", _boosted_speed)


## No marks left from an earlier race.
func _sim_reset(race: Race) -> void:
	for car in race.cars:
		car.data_of(info.id).erase("pad")


## wheel_pass wrapped: the original, with the probing car known to _on_pad.
func _wheel_pass(w: CarWheels, i: int, original: Callable) -> bool:
	_probing = w.sim
	var moved: bool = original.call(w, i)
	_probing = null
	return moved


## The piece's point callable: a wheel of the probing car on the pad's road (not its verge) marks it.
func _on_pad(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i, _tile: Dictionary) -> void:
	if _probing != null and hit.surface == TrackMap.ROAD:
		_probing.data_of(info.id)["pad"] = true


## update_car_speed wrapped: the original, then a marked car on the ground gains the boost.
func _boosted_speed(car: CarSim, input: int, original: Callable) -> void:
	original.call(car, input)
	var data := car.data_of(info.id)
	if not data.get("pad", false):
		return
	data.erase("pad")
	if not car.on_ground or car.crash_state != 0 or car.speed2 >= MAX_SPEED:
		return
	car.speed2 = mini(car.speed2 + int(get_option("strength")) * MPH, MAX_SPEED)
	car.speed = car.speed2
	boosts += 1


## The race's drawing (both pieces: the game turns it with the stand-in): a dark road the tile's
## length with pale edges and six chevrons pointing out from the middle, glowing in a wave that runs
## outwards (a shader on the picture's clock: view only).
func _model(_info: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.add_child(_slab(Vector3(3.2, 0.04, 10.24), Vector3(0, 0.02, 0), Color(0.22, 0.22, 0.25)))
	for side: float in [-1.55, 1.55]:
		root.add_child(_slab(Vector3(0.1, 0.045, 10.24), Vector3(side, 0.0225, 0), Color(0.85, 0.85, 0.85)))
	var arrows := MeshInstance3D.new()
	arrows.mesh = _chevrons()
	arrows.material_override = _glow_material()
	arrows.position.y = 0.05
	root.add_child(arrows)
	return root


func _slab(size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	box.material = material
	var node := MeshInstance3D.new()
	node.mesh = box
	node.position = at
	return node


## Three chevrons each way from the tile's middle, flat on the road; UV.x the chevron's step out
## from the middle (0-2), which the shader's wave follows.
static func _chevrons() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for dir: float in [-1.0, 1.0]:
		for step in 3:
			var tip := dir * (1.6 + step * 1.3)
			var back := tip - dir * 0.8
			var thick := 0.35
			for wing: float in [-1.1, 1.1]:
				var quad := [Vector3(0, 0, tip), Vector3(wing, 0, back), Vector3(wing, 0, back - dir * thick), Vector3(0, 0, tip - dir * thick)]
				for k: int in [0, 1, 2, 0, 2, 3]:
					st.set_uv(Vector2(step / 2.0, 0))
					st.add_vertex(quad[k])
	return st.commit()


static func _glow_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 glow : source_color;
void fragment() {
	float wave = 0.55 + 0.45 * sin(TIME * 7.0 - UV.x * 4.0);
	ALBEDO = glow * (0.6 + 0.6 * wave);
	EMISSION = glow * wave * 2.0;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("glow", Vector3(GLOW.r, GLOW.g, GLOW.b))
	return material


## The editor's icon: a dark road down the tile with pale edges and two orange chevrons each way
## from the middle, the rest transparent (the terrain shows).
static func _icon() -> Image:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in 16:
		for x in range(4, 12):
			img.set_pixel(x, y, Color(0.8, 0.8, 0.8) if x == 4 or x == 11 else Color(0.25, 0.25, 0.28))
	for top: int in [1, 4]:
		for k in 3:
			img.set_pixel(7 - k, top + k, GLOW)
			img.set_pixel(8 + k, top + k, GLOW)
			img.set_pixel(7 - k, 14 - top - k, GLOW)
			img.set_pixel(8 + k, 14 - top - k, GLOW)
	return img


static func _turned(img: Image) -> Image:
	var out := img.duplicate() as Image
	out.rotate_90(CLOCKWISE)
	return out
