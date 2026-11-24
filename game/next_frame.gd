class_name NextFrame
extends RefCounted
## Every wait for the next frame goes through of(): once the game quits, no
## wait returns, so no loop runs on the race or screens that quitting freed.

static var quitting := false


static func of(tree: SceneTree) -> void:
	await tree.process_frame
	while quitting:
		await tree.process_frame
