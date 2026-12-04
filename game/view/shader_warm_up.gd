class_name ShaderWarmUp
extends SubViewport
## Godot's Compatibility renderer compiles a shader at its first draw, so a
## race view draws its cars and plugins' samples once as it loads, unseen.

## The samples' place in front of the viewport's camera, inside its view.
const DISTANCE := 5.0

var _eye := Camera3D.new()
## True once the one picture is asked for; no sample joins after that.
var _drawn := false


## A viewport of `world` that draws nothing until draw().
func _init(world: World3D) -> void:
	world_3d = world
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_eye.cull_mask = ViewRegistry.layer_bit(ViewRegistry.LAYER_WARM_UP)
	add_child(_eye)


## `node` in the picture, freed with it: a Node3D in front of the camera on
## LAYER_WARM_UP, a CanvasItem in the viewport's 2D. False after draw().
func hold(node: Node) -> bool:
	if _drawn:
		return false
	if node is Node3D:
		ViewRegistry.put_on_layer(node, ViewRegistry.LAYER_WARM_UP)
		(node as Node3D).position = Vector3(0.0, 0.0, -DISTANCE)
		_eye.add_child(node)
	else:
		add_child(node)
	return true


## Draws copies of the meshes under `nodes` and the held samples once, then
## frees the viewport.
func draw(nodes: Array[Node3D]) -> void:
	for node in nodes:
		for shown in _drawn_under(node):
			hold(_copy(shown))
	_drawn = true
	_eye.current = true
	render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.frame_post_draw.connect(queue_free, CONNECT_ONE_SHOT)


static func _copy(shown: MeshInstance3D) -> MeshInstance3D:
	var copy := MeshInstance3D.new()
	copy.mesh = shown.mesh
	copy.material_override = shown.material_override
	copy.material_overlay = shown.material_overlay
	for i in shown.get_surface_override_material_count():
		copy.set_surface_override_material(i, shown.get_surface_override_material(i))
	return copy


static func _drawn_under(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node)
	for child in node.get_children():
		out.append_array(_drawn_under(child))
	return out
