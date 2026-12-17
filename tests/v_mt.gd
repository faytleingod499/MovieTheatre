# renders for looking at: the screen on the real lake, and the menu. xvfb-run ... --path <game> -s v_mt.gd
extends SceneTree
var out = "/tmp/shots"

func _init():
	call_deferred("run")

func wait(sec):
	yield(create_timer(sec), "timeout")

func shot(name):
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	var img = root.get_texture().get_data()
	img.flip_y()
	img.save_png(out + "/" + name + ".png")

func run():
	Directory.new().make_dir_recursive(out)
	yield(wait(3.5), "completed")
	OS.window_size = Vector2(1600, 900)
	for c in root.get_children():
		if c is CanvasLayer or c.get_node_or_null("CanvasLayer") != null:
			for n in [c] + c.get_children():
				if n is CanvasLayer:
					for k in n.get_children():
						if k is CanvasItem:
							k.visible = false
	var map = load("res://Scenes/Map/main_map.tscn").instance()
	root.add_child(map)
	yield(wait(1.0), "completed")
	var space = root.get_world().direct_space_state
	var lake = map.get_node("zones/main_zone/lake_water")
	var box = []
	for w in lake.get_children():
		box.append(w.global_transform.origin)
	# the most open water: a point with water all around it
	var best = Vector3()
	var best_n = -1
	var best_dir = Vector3(0, 0, 1)
	var wet = {}
	for w in box:
		for dx in range(-8, 9, 4):
			for dz in range(-8, 9, 4):
				var h = space.intersect_ray(w + Vector3(dx, 40, dz), w + Vector3(dx, -40, dz), [], 1 | 256)
				if not h.empty() and h["collider"].is_in_group("valid_water"):
					var n = 0
					for i in range(32):
						var r = 8.0 + 8.0 * (i % 2)
						var q = h["position"] + Vector3(cos(i * PI / 16), 0, sin(i * PI / 16)) * r
						var k = space.intersect_ray(q + Vector3.UP * 40, q - Vector3.UP * 40, [], 1 | 256)
						if not k.empty() and k["collider"].is_in_group("valid_water"):
							n += 1
					if n > best_n:
						best_n = n
						best = h["position"]
	var at = best
	print("open water ", at, " score ", best_n)
	var scr = load("res://mods/MovieTheatre/screen.gd").new()
	scr.build(14.0)
	root.add_child(scr)
	scr.global_transform = Transform(Basis(), at)
	var cam = Camera.new()
	root.add_child(cam)
	cam.current = true
	cam.far = 500
	cam.look_at_from_position(at + Vector3(5, 10, 24), at + Vector3(0, 4, 0), Vector3.UP)
	yield(wait(2.0), "completed")
	yield(shot("white"), "completed")
	var img = Image.new()
	img.load("/tmp/frame.png")
	var tex = ImageTexture.new()
	tex.create_from_image(img)
	scr.show_texture(tex)
	yield(shot("film"), "completed")
	cam.look_at_from_position(at + Vector3(22, 6, -18), at + Vector3(0, 3, 0), Vector3.UP)
	yield(shot("back"), "completed")

	cam.look_at_from_position(at + Vector3(0, 6, 24), at + Vector3(0, 4, 0), Vector3.UP)
	var m = load(OS.get_environment("TESTS") + "/client.gd").new()
	var feet = Spatial.new()
	root.add_child(feet)
	m.feet = feet
	root.add_child(m)
	m.mine = {"pos": at, "yaw": 0.0, "width": 14.0, "zone": "main_zone", "zone_owner": -1, "video": "dQw4w9WgXcQ", "state": "s", "at": 30.0, "since": 0.0}
	var other = {"pos": at + Vector3(30, 0, -20), "yaw": 0.0, "width": 12.0, "zone": "main_zone", "zone_owner": -1, "video": "dQw4w9WgXcQ", "state": "p", "at": 30.0, "seen": 0.0, "seq": 1, "title": "Big Buck Bunny 60fps 4K - Official Blender Foundation Short"}
	var own = m.mine.duplicate()
	own["title"] = "Cozy lake ambience"
	own["seen"] = 0.0
	own["seq"] = 1
	m.mine["title"] = "Cozy lake ambience"
	m.shows = {1: own, 7: other}
	m.screens = {1: scr, 7: scr}
	m.tuned = 7
	m.durations["dQw4w9WgXcQ"] = 212.0
	m.themed = true
	var theme = load("res://Assets/Themes/main.tres")
	m.menu.theme = theme
	m.button.theme = theme
	m.menu.visible = true
	m._update_menu()
	m.button.visible = true
	m.set_process(false)
	yield(wait(0.5), "completed")
	yield(shot("menu"), "completed")
	print("done")
	quit()
