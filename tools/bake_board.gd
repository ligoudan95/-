extends SceneTree


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var board := preload("res://tools/board_art.gd").new()
	viewport.add_child(board)
	for layer in ["forest","terrain","pieces"]:
		viewport.size = Vector2i(1040,72) if layer=="pieces" else Vector2i(1040,720)
		board.layer = layer
		board.queue_redraw()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		if image.is_empty() or image.save_png("res://data/ui/"+layer+".png") != OK:
			quit(1)
			return
	quit(0)
