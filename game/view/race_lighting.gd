class_name RaceLighting
extends RefCounted
## ViewRegistry entry "lighting": the race's environment, lights and materials.
## The default is unlit, with the sky colour (material 17) as background.


## The race's Environment; `sky` is the sky colour.
func environment(sky: Color) -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = sky
	return env


## True: SkyView is not built and environment()'s background stays.
func own_sky() -> bool:
	return false


## Runs once the race's scene under `root` is built: lights, shadows and
## materials go here.
func finish(_root: Node3D, _world_env: WorldEnvironment) -> void:
	pass


## Meshes change at runtime, so only material_overlay/override last; both lose
## TrackMesh's shader culling (sectors, one-sided faces, z-bias children).
static func each_mesh(root: Node, fn: Callable) -> void:
	for child in root.get_children():
		if child is MeshInstance3D:
			fn.call(child)
		each_mesh(child, fn)
