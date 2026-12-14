# the mouse ray on the real map: points the camera at the lake, puts the mouse in the middle, places the ghost there
extends SceneTree
func _init():
	call_deferred("run")
func wait(s):
	yield(create_timer(s), "timeout")
func run():
	yield(wait(3.5), "completed")
	OS.window_size = Vector2(1600, 900)
	for c in root.get_children():
		for n in [c] + c.get_children():
			if n is CanvasLayer:
				for k in n.get_children():
					if k is CanvasItem:
						k.visible = false
	var map = load("res://Scenes/Map/main_map.tscn").instance()
	root.add_child(map)
	yield(wait(1.0), "completed")
	var water = Vector3(69.6, 2.54, -4.27)
	var feet = Spatial.new()
	root.add_child(feet)
	feet.global_transform.origin = water + Vector3(-34, 3, 22)
	var cam = Camera.new()
	cam.far = 500
	root.add_child(cam)
	cam.current = true
	cam.look_at_from_position(feet.global_transform.origin + Vector3(0, 6, 8), water, Vector3.UP)
	var m = load(OS.get_environment("TESTS") + "/client.gd").new()
	m.feet = feet
	root.add_child(m)
	m.set_process(false)
	yield(wait(0.5), "completed")
	Input.warp_mouse_position(Vector2(800, 450))
	yield(wait(0.3), "completed")
	print("mouse ", root.get_mouse_position())
	var hit = m._mouse_ground()
	print("hit ", hit)
	print("ok" if hit != null and hit.distance_to(water) < 4.0 and abs(hit.y - water.y) < 0.3 else "FAIL", " mouse ray lands on the water at the aimed point")
	m.start_placing()
	m.grab_at = hit
	m._move_ghost()
	yield(wait(0.5), "completed")
	var img = root.get_texture().get_data()
	img.flip_y()
	img.save_png("/tmp/shots/grab.png")
	quit()
