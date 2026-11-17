extends StuntsPlugin
## An example of the view and sound tables (game/modding/view_registry.gd, sound_registry.gd): every
## piece only changes what is seen or heard, so races and replays stay the original's. No flags or
## env vars; its option "car" (settings.cfg [plugin.views_and_sound], default true) switches the car.
##   lighting       an Environment with tone mapping and glow, and a sun with shadows (the game's own
##                  drawings are unshaded: it lights only this plugin's models)
##   models         palms (element 0x97) as a lit trunk and crown, lakes (terrain 1) as a lit water plane
##   car_view       the cars as lit boxes (car.glb beside this file instead, when there) whose wheels
##                  turn with the steering and spin with the speed, at the simulation's interpolated pose
##   camera         "Helicopter" after the original's four on C, high above the followed car
##   post_process   a vignette over the whole picture
##   race_frame     the followed car's speed and gear in an overlay
##   sound          a "Silent" card on the Options menu's Sound card button; a beep, and the card's wall
##                  hit, on every crash; a "ping" event kind, emitted when the followed car passes
##                  100 mph, heard as a beep and a note on the card's own voice (an AdLib channel or
##                  an MT-32 MIDI channel)
##   menu_song      the title song replaced by title.ogg beside this file, when there

const VIGNETTE := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
void fragment() {
	vec2 d = SCREEN_UV - vec2(0.5);
	COLOR = vec4(texture(screen, SCREEN_UV).rgb * (1.0 - 0.6 * dot(d, d)), 1.0);
}
"""

var beep: AudioStreamWAV
var ping_kind := -1
var _speed_label: Label
var _fast := false
var _frames := 0


func _plugin_loaded() -> void:
	var views := game.views
	views.replace("lighting", func(_view: TrackView, _previous: Callable) -> RaceLighting: return Lighting.new(), info.id)
	views.set_element_model(0x97, _palm, info.id)
	views.set_terrain_model(1, _lake, info.id)
	if bool(get_option("car", true)):
		var glb := path("car.glb")
		views.replace("car_view", func(_view: TrackView, _index: int, _previous: Callable) -> CarView: return BoxCar.new(self, glb), info.id)
	views.add_camera({"id": "views_and_sound.helicopter", "label": "Helicopter", "like": 2, "place": _helicopter}, info.id)
	var shader := Shader.new()
	shader.code = VIGNETTE
	var material := ShaderMaterial.new()
	material.shader = shader
	views.add_pass("views_and_sound.vignette", material, 0, info.id)
	var sounds := game.sounds
	sounds.add_backend({"id": "silent", "label": "Silent", "make": func(_dir: String) -> SoundBackend: return Silent.new()}, info.id)
	beep = _tone(880.0, 0.15)
	sounds.on_event(RaceState.SOUND_CRASH, _crashed, info.id)
	ping_kind = sounds.event_kind("views_and_sound.ping")
	sounds.on_event(ping_kind, _pinged, info.id)


func _race_scene(scene: Dictionary) -> void:
	_speed_label = Label.new()
	_speed_label.position = Vector2(16, 16)
	_speed_label.add_theme_font_size_override("font_size", 32)
	(scene["overlay"] as Callable).call(5).add_child(_speed_label)
	_frames = 0
	_fast = false
	log_info("race scene: %d cars" % scene["cars"])


func _race_frame(frame: Dictionary) -> void:
	_frames += 1
	var car: Dictionary = frame["cars"][frame["followed"]]
	if (car["mph"] >= 100.0) != _fast:
		_fast = not _fast
		if _fast:
			game.sounds.emit([ping_kind, frame["followed"]])
	_speed_label.text = "%d mph  gear %d%s" % [int(car["mph"]), car["gear"], "  (%s)" % frame["plugin_camera"] if frame["plugin_camera"] != "" else ""]


func _race_end(_race: Dictionary) -> void:
	log_info("%d pictures drawn" % _frames)


func _menu_song(song: Dictionary) -> Dictionary:
	if song["part"] == "TITL" and FileAccess.file_exists(path("title.ogg")):
		var out := song.duplicate()
		out["stream"] = load_sound("title.ogg")
		return out
	return song


## High above and behind the followed car, looking down at it.
func _helicopter(frame: Dictionary) -> Transform3D:
	var car: Transform3D = frame["cars"][frame["followed"]]["transform"]
	var at := car.origin
	var eye := at + car.basis.z * 6.0 + Vector3(0, 14, 0)
	return Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye)


## A ping: a beep, and C6 for a fifth of a second on the card's voice (AdLib channel 8 with the
## default patch, or the MT-32's MIDI channel 2 as program 11, a vibraphone).
func _pinged(_event: Array) -> void:
	game.sounds.play(beep, -6.0, 2.0)
	if game.sound_card == "mt":
		game.sounds.note_on(1, 84, 100, 11, 0.2)
	else:
		game.sounds.note_on(8, 84, 100, null, 0.2)


func _crashed(event: Array) -> void:
	game.sounds.play(beep, -6.0)
	game.sounds.play_effect(0x10, event[1])


func _palm(_tile: Dictionary) -> Node3D:
	var root := Node3D.new()
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.08
	cyl.bottom_radius = 0.14
	cyl.height = 4.0
	cyl.material = _lit(Color(0.45, 0.3, 0.15))
	trunk.mesh = cyl
	trunk.position.y = 2.0
	root.add_child(trunk)
	var crown := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 0.7
	sphere.material = _lit(Color(0.15, 0.55, 0.15))
	crown.mesh = sphere
	crown.position.y = 4.0
	root.add_child(crown)
	return root


func _lake(_tile: Dictionary) -> Node3D:
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(TrackScenery.TILE, TrackScenery.TILE)
	var water := _lit(Color(0.1, 0.3, 0.6))
	water.metallic = 0.3
	water.roughness = 0.1
	mesh.material = water
	plane.mesh = mesh
	plane.position.y = 0.01
	var root := Node3D.new()
	root.add_child(plane)
	return root


static func _lit(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m


## A sine tone of `hz` for `seconds`, 16 bit mono.
static func _tone(hz: float, seconds: float) -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	data.resize(int(rate * seconds) * 2)
	for i in data.size() / 2:
		data.encode_s16(i * 2, int(sin(TAU * hz * i / rate) * 12000.0 * (1.0 - float(i) / (data.size() / 2))))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


class Lighting extends RaceLighting:
	func environment(view: TrackView) -> Environment:
		var env := super(view)
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.glow_enabled = true
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.6, 0.65, 0.75)
		return env

	func finish(view: TrackView, _world_env: WorldEnvironment) -> void:
		var sun := DirectionalLight3D.new()
		sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(30), 0)
		sun.shadow_enabled = true
		view.add_child(sun)


## The car as a lit box with four wheels (or car.glb), at CarView's pose: the original's own meshes are
## left out (update_wheels does not build them).
class BoxCar extends CarView:
	var _plugin: StuntsPlugin
	var _glb := ""
	var _wheels: Array[Node3D] = []
	var _spin := 0.0

	func _init(plugin: StuntsPlugin, glb: String) -> void:
		_plugin = plugin
		_glb = glb

	func setup(parent: Node, car_shape: StuntsShape, meshes: ShapeMesh, paint_job := 0) -> void:
		super(parent, car_shape, meshes, paint_job)
		node.mesh = null
		var model: Node3D = _plugin.load_scene(_glb) if FileAccess.file_exists(_glb) else null
		if model == null:
			model = MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.8, 0.35, 1.9)
			box.material = _plugin._lit(Color(0.8, 0.1, 0.1) if paint_job == 0 else Color(0.1, 0.2, 0.8))
			(model as MeshInstance3D).mesh = box
			model.position.y = 0.35
			for k in 4:
				var wheel := MeshInstance3D.new()
				var cyl := CylinderMesh.new()
				cyl.top_radius = 0.16
				cyl.bottom_radius = 0.16
				cyl.height = 0.12
				cyl.material = _plugin._lit(Color(0.05, 0.05, 0.05))
				wheel.mesh = cyl
				var pivot := Node3D.new()
				pivot.position = Vector3(0.42 if k % 2 == 0 else -0.42, 0.16, -0.65 if k < 2 else 0.65)
				wheel.rotation.z = PI / 2
				pivot.add_child(wheel)
				node.add_child(pivot)
				_wheels.append(pivot)
		node.add_child(model)

	func update_wheels(sim: CarSim, _camera: Camera3D) -> void:
		_spin += sim.speed / 256.0 * 0.447 * node.get_process_delta_time() / 0.16  # mph to m/s over the radius
		for k in _wheels.size():
			var steer := -sim.front_wheel_angle / 4.0 * CarWheels.UNIT if k < 2 else 0.0
			_wheels[k].basis = Basis(Vector3.UP, steer) * Basis(Vector3.RIGHT, -_spin)


## A card with no sound at all: the songs and the race are silent.
class Silent extends SoundBackend:
	func _init() -> void:
		ok = true
