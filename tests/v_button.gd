extends SceneTree
func _init():
	call_deferred("run")
func run():
	yield(create_timer(3.5), "timeout")
	OS.window_size = Vector2(1600, 900)
	var bg = ColorRect.new()
	bg.color = Color(0.55, 0.62, 0.45)
	bg.rect_size = Vector2(1600, 900)
	root.add_child(bg)
	var m = load(OS.get_environment("TESTS") + "/client.gd").new()
	root.add_child(m)
	m.set_process(false)
	m.button.visible = true
	m.button.rect_position = Vector2(20, 20)
	var hover = load(OS.get_environment("TESTS") + "/client.gd").new()
	root.add_child(hover)
	hover.set_process(false)
	hover.button.visible = true
	hover.button.rect_position = Vector2(70, 20)
	hover.btn_hover = true
	hover.playing_count = 2
	hover.button.update()
	var many = load(OS.get_environment("TESTS") + "/client.gd").new()
	root.add_child(many)
	many.set_process(false)
	many.button.visible = true
	many.button.rect_position = Vector2(120, 20)
	many.playing_count = 12
	many.button.update()
	yield(create_timer(0.5), "timeout")
	var img = root.get_texture().get_data()
	img.flip_y()
	img.save_png("/tmp/shots/button.png")
	quit()
