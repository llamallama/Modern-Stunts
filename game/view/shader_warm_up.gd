class_name ShaderWarmUp
extends RefCounted
## Godot's Compatibility renderer compiles a shader at its first draw, so a
## race draws its cars once as it loads, in a viewport nobody sees.

## The copies' place in front of the viewport's camera, inside its view.
const DISTANCE := 5.0


## Draws the meshes under `nodes` once in the world of `camera`, from a
## viewport under `parent` that is freed after that draw.
static func draw_once(parent: Node, camera: Camera3D, nodes: Array[Node3D]) -> void:
	var viewport := SubViewport.new()
	viewport.world_3d = camera.get_world_3d()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var eye := Camera3D.new()
	eye.cull_mask = ViewRegistry.layer_bit(ViewRegistry.LAYER_WARM_UP)
	viewport.add_child(eye)
	for node in nodes:
		for drawn in _drawn_under(node):
			var copy := MeshInstance3D.new()
			copy.mesh = drawn.mesh
			copy.material_override = drawn.material_override
			copy.material_overlay = drawn.material_overlay
			for i in drawn.get_surface_override_material_count():
				copy.set_surface_override_material(i, drawn.get_surface_override_material(i))
			copy.layers = eye.cull_mask
			copy.position = Vector3(0.0, 0.0, -DISTANCE)
			eye.add_child(copy)
	parent.add_child(viewport)
	eye.current = true
	RenderingServer.frame_post_draw.connect(viewport.queue_free, CONNECT_ONE_SHOT)


static func _drawn_under(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node)
	for child in node.get_children():
		out.append_array(_drawn_under(child))
	return out
