extends SceneTree
var fails = 0
var passes = 0
var Main
var Tools
var a
var b
var world

class Feet:
	extends Spatial
	var current_zone = "main_zone"
	var current_zone_owner = -1
	var owner_id = 0
	var hud = null

func ok(cond, what):
	if cond:
		passes += 1
		print("ok ", what)
	else:
		fails += 1
		print("FAIL ", what)

func _init():
	call_deferred("run")

func wait(sec):
	yield(create_timer(sec), "timeout")

func make(id, lobby, at):
	var feet = Feet.new()
	feet.owner_id = id
	world.add_child(feet)
	feet.global_transform.origin = at
	feet.add_to_group("player")
	var m = load(OS.get_environment("TESTS") + "/client.gd").new()
	m.me = id
	m.lobby_data = lobby
	m.feet = feet
	root.add_child(m)
	return m

func run():
	if OS.get_environment("MT_PCK") != "":
		print("ok pck ", ProjectSettings.load_resource_pack(OS.get_environment("MT_PCK")))
	create_timer(170).connect("timeout", self, "_watchdog")
	Tools = load("res://mods/MovieTheatre/tools.gd")
	# links
	var id = "dQw4w9WgXcQ"
	for good in [id, "https://www.youtube.com/watch?v=" + id, "youtu.be/" + id + "?si=abc", "https://m.youtube.com/watch?app=desktop&v=" + id + "&t=4", "https://youtube.com/shorts/" + id]:
		ok(Tools.video_id(good) == id, "link " + good)
	for bad in ["", "https://evil.com/watch?v=" + id, "https://youtube.com.evil.com/watch?v=" + id, "--exec=calc", "https://youtu.be/" + id + " --exec calc", id + "x", "file:///c:/x", "https://youtu.be/" + id + "\"&calc"]:
		ok(Tools.video_id(bad) == "", "refused " + bad)
	ok(not Tools.safe_url("file:///x") and not Tools.safe_url("https://a b") and Tools.safe_url("https://x.googlevideo.com/v?a=1&b=2"), "only plain https addresses")
	var parsed = Tools.parse_output("TITLE:Hi\nhttps://v\nhttps://a\n")
	ok(parsed["title"] == "Hi" and parsed["urls"] == ["https://v", "https://a"], "yt-dlp output read")
	ok(Tools.parse_output("ERROR: [youtube] private\n")["error"] == "[youtube] private", "yt-dlp error kept")
	var h = "a".repeat(64)
	var h2 = "B".repeat(64)
	ok(Tools.expected_hash(h + "  other\n" + h2 + "  yt-dlp.exe\n", "yt-dlp.exe") == h2.to_lower(), "hash by name")
	ok(Tools.expected_hash("\nAlgorithm : SHA256\nHash      : " + h2 + "\nPath : C:\\x\\deno.zip\n", "deno.zip") == h2.to_lower(), "Deno's hash file")
	ok(Tools.expected_hash(h + "  one\n" + h2 + "  two\n", "three") == "", "no hash for a file not listed")

	world = Spatial.new()
	root.add_child(world)
	var lobby = {}
	a = make(1, lobby, Vector3(0, 0, 0))
	b = make(2, lobby, Vector3(3, 0, 0))
	yield(wait(0.3), "completed")
	ok(a.decode("1;0;0;0;0;12;main_zone;-1;" + id + ";p;5;1") != null, "good line read")
	for bad in ["", "2;0;0;0;0;12;main_zone;-1;;n;0;1", "1;nan;0;0;0;12;main_zone;-1;;n;0;1", "1;0;0;0;0;12;Bad Zone;-1;;n;0;1", "1;0;0;0;0;12;main_zone;-1;rm -rf;p;0;1", "1;0;0;0;0;12;main_zone;-1;;x;0;1", "x".repeat(500)]:
		ok(a.decode(bad) == null, "bad line refused: " + bad.left(40))
	ok(a.decode("1;0;0;0;0;9999;main_zone;-1;;p;0;1")["width"] == 24.0, "huge screen clamped")

	# grab and move: the screen goes where the mouse points and faces the placer
	a.start_placing()
	a.grab_at = Vector3(20, 0, 5)
	a._move_ghost()
	var spot = a.placement()
	var front = Basis(Vector3.UP, spot["yaw"]).z
	ok(spot["pos"] == Vector3(20, 0, 5) and front.dot((Vector3(0, 0, 0) - spot["pos"]).normalized()) > 0.99, "follows the mouse and faces me")
	a.place_turn = deg2rad(90)
	ok(abs(wrapf(a.placement()["yaw"] - spot["yaw"] - deg2rad(90), -PI, PI)) < 0.001, "turning adds to it")
	var right = InputEventMouseButton.new()
	right.button_index = BUTTON_RIGHT
	right.pressed = true
	a._input(right)
	ok(a.ghost == null and a.mine == null, "right click cancels")
	a.place_distance = 18.0
	a.start_placing()
	ok(a.ghost != null and a.grab_at == null, "ghost shown")
	var click = InputEventMouseButton.new()
	click.button_index = BUTTON_LEFT
	click.pressed = true
	a._input(click)
	ok(a.ghost == null and a.mine != null, "click places")
	yield(wait(1.0), "completed")
	ok(a.screens.has(1) and b.screens.has(1), "both see the screen")
	ok(a.screens[1].global_transform.origin.distance_to(b.screens[1].global_transform.origin) < 0.05, "in the same place")
	ok(b.mine == null, "the watcher owns nothing")
	b.play_link(id)
	b.stop_film()
	ok(a.mine["video"] == "" and not lobby.has(2), "the watcher cannot control it")

	a.play_link("https://youtu.be/" + id)
	yield(wait(9.0), "completed")
	ok(a.session != null and a.session.state == "playing", "owner playing")
	ok(b.session != null and b.session.state == "playing", "watcher playing")
	ok(a.screens[1].picture.visible and b.screens[1].picture.visible, "picture on both")
	print("positions ", a.session.position(), " ", b.session.position())
	ok(abs(a.session.position() - b.session.position()) < 1.5, "in step")
	a.pause_or_resume()
	var at = a.mine["at"]
	yield(wait(1.5), "completed")
	ok(a.session == null and b.session == null and a.mine["state"] == "s", "paused for both")
	ok(a.screens[1].picture.visible and b.screens[1].picture.visible, "still picture stays")
	a.pause_or_resume()
	yield(wait(3.0), "completed")
	ok(a.session != null and a.session.state == "playing" and a.session.position() >= at, "resumed where it was")
	a.seek(10.0 - a.my_position() + at)
	yield(wait(9.0), "completed")
	print("after seek ", a.session.position(), " ", b.session.position() if b.session != null else -1)
	ok(a.session.position() > at + 10 and b.session != null and abs(a.session.position() - b.session.position()) < 1.5, "seek followed")

	# a late joiner comes in the middle of the film
	var c = make(3, lobby, Vector3(-3, 0, 0))
	yield(wait(11.0), "completed")
	ok(c.session != null and c.session.state == "playing" and abs(c.session.position() - a.session.position()) < 2.0, "late joiner catches up (%s vs %.1f)" % [c.session.position() if c.session else "none", a.session.position()])
	# a second screen, put up by c; b is nearer to a's
	c.place_distance = 40.0
	c.start_placing()
	c.confirm_placing()
	c.play_link("abcdefghijk")
	a.play_link(id)
	yield(wait(9.0), "completed")
	ok(b.screens.has(3) and b.watching == 1, "two screens: the nearest plays")
	ok(b.shows[1]["title"] == "Test film " + id, "owner's film title shared")
	b.tune(3)
	yield(wait(9.0), "completed")
	ok(b.watching == 3 and b.session != null and b.session.state == "playing", "tuned in to the farther screen")
	ok(b.audio is AudioStreamPlayer and not (b.audio is AudioStreamPlayer3D), "tuned in: sound like a car radio")
	b._update_screen_list()
	ok(b.screen_list.get_child_count() == 3 and b.screen_list.get_child(2).get_child(1).text == "Tuned in", "screens list marks the tuned one")
	print("line: ", b.screen_list.get_child(1).get_child(0).text)
	c.remove_screen()
	yield(wait(2.0), "completed")
	ok(b.tuned == 0 and b.watching == 1, "screen taken down: back to the nearest")
	b.tune(0)
	ok(b.volume == 1.0 and b.volume_slider.max_value == 2.0 and b.volume_label.text == "100%", "volume starts at 100%, goes to 200%")
	b.volume_slider.value = 2.0
	ok(b.volume_label.text == "200%", "200% shown")
	var probe = AudioStreamPlayer.new()
	b._set_volume(probe)
	ok(abs(probe.volume_db - 6.02) < 0.05, "200% is +6 dB")
	b.volume_slider.value = 0.0
	b._set_volume(probe)
	ok(probe.volume_db <= -79.0, "0% is silent")
	probe.free()
	b.volume_slider.value = 1.0
	ok(a.decode("1;0;0;0;0;12;main_zone;-1;" + id + ";p;5;1;Hi [b]x;y") == null, "extra fields refused")
	ok(a.decode("1;0;0;0;0;12;main_zone;-1;" + id + ";p;5;1;Hi [b]x\\" + "")["title"] == "Hi bx", "title cleaned")
	c.feet.global_transform.origin = Vector3(500, 0, 0)
	yield(wait(1.0), "completed")
	ok(c.session == null, "walking far away stops the download")
	# the film is 40 s: run it to its end
	a.seek(36.0 - a.my_position())
	yield(wait(9.0), "completed")
	ok(a.mine["state"] == "n" and a.mine["video"] == "", "film ends by itself")
	ok(b.session == null and not b.screens[1].picture.visible, "white screen again")
	a.play_link(id)
	yield(wait(3.0), "completed")
	a.stop_film()
	yield(wait(1.0), "completed")
	ok(a.session == null and b.session == null and not b.screens[1].picture.visible, "stop")
	a.remove_screen()
	yield(wait(1.0), "completed")
	ok(a.screens.empty() and b.screens.empty() and lobby[1] == "", "screen removed for both")
	for m in [a, b, c]:
		m._stop_session()
		m.queue_free()
	print("SUMMARY ", passes, " passed, ", fails, " failed")
	quit()

func _watchdog():
	print("FAIL watchdog")
	quit()
