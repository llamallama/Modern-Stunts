class_name RaceLighting
extends RefCounted
## The race scene's environment, lights and the default drawings' materials (ViewRegistry entry
## "lighting"; not in the original). This default is today's look: an Environment with the sky colour
## (material 17) as its background, which SkyView then turns to its canvas background (layers up to
## -1); no lights (every default material is unshaded) and the materials as TrackMesh and ShapeMesh
## make them. A plugin's lighting extends this class: environment() makes its own Environment (ambient
## light, fog, tone mapping, glow; a sky of its own, its background, with own_sky() true, which leaves
## the original's horizon and clouds out), and finish() adds its lights and shadows and gives the
## default drawings other materials once the race's scene is built (each_mesh walks them; their meshes
## change with the animated paints, the view sectors and the brake lights, so a material_overlay or
## material_override lasts, a surface override does not). Either one drops the original's visibility,
## which lives in TrackMesh's vertex shader (the view-sector cull masks, the facing test of one-sided
## polygons, z-bias children of a hidden parent): a material_override shows the hidden polygons, a
## material_overlay draws them over the picture. No flags or env vars.


## The race's Environment, before the sky (SkyView.build) takes its background unless own_sky().
func environment(view: TrackView) -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = view.meshes.material_color(17)
	return env


## The Environment's background is the lighting's own (environment()'s sky): SkyView is not built, so
## it keeps it. False: SkyView's horizon and clouds take the background (its canvas layer -1).
func own_sky() -> bool:
	return false


## The race's scene is built (the track, the cars, the sky): lights, shadows and materials go here.
func finish(_view: TrackView, _world_env: WorldEnvironment) -> void:
	pass


## `fn(node: MeshInstance3D)` for every MeshInstance3D under `root` (the race: TrackView).
static func each_mesh(root: Node, fn: Callable) -> void:
	for child in root.get_children():
		if child is MeshInstance3D:
			fn.call(child)
		each_mesh(child, fn)
