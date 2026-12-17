extends SceneTree
var fails = 0
var passes = 0
var Main
var Tools
var T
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
	create_timer(300).connect("timeout", self, "_watchdog")
	Tools = load("res://mods/MovieTheatre/tools.gd")
	T = load("res://mods/MovieTheatre/main.gd")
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

	# the button hides while a game window is open, like the other mods' buttons
	var hud = load(OS.get_environment("TESTS") + "/stub_hud.gd").new()
	root.add_child(hud)
	a.feet.hud = hud
	a._process(0.016)
	ok(a.button.visible, "button shown with no window open")
	hud.popups.append("INVENTORY")
	a._process(0.016)
	ok(not a.button.visible, "button hidden while a game window is open")
	hud.popups.clear()
	hud.menu = 3
	a._process(0.016)
	ok(not a.button.visible, "button hidden while a game menu is open")
	hud.menu = 0
	a._open_menu()
	a._process(0.016)
	ok(a.button.visible and a.menu.visible, "our own menu doesn't hide it")
	a._close_menu()
	a.feet.hud = null
	hud.queue_free()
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
	ok(a.screens.has(1) and not b.screens.has(1), "someone else's screen stays hidden until you tune in")
	b._update_screen_list()
	ok(b.screen_list.get_child_count() == 1 and b.screen_list.get_child(0).get_child(1).text == "Tune in", "but it is in the list")
	b.tune(1)
	ok(b.screens.has(1), "tuning in makes it appear")
	ok(a.screens[1].global_transform.origin.distance_to(b.screens[1].global_transform.origin) < 0.05, "in the same place")
	ok(b.mine == null, "the watcher owns nothing")
	b.play_link(id)
	b.stop_film()
	ok(a.mine["video"] == "" and not lobby.has(2), "the watcher cannot control it")

	a.play_link("https://youtu.be/" + id)
	ok(a.tuned == 1, "playing a film tunes the owner in to their own screen")
	yield(wait(9.0), "completed")
	ok(a.session != null and a.session.state == "playing", "owner playing")
	ok(b.session != null and b.session.state == "playing", "watcher playing")
	ok(b.audio is AudioStreamPlayer and not (b.audio is AudioStreamPlayer3D), "the same sound from every side")
	ok(a.screens[1].picture.visible and b.screens[1].picture.visible, "picture on both")
	print("positions ", a.session.position(), " ", b.session.position())
	ok(abs(a.session.position() - b.session.position()) < 1.5, "in step")
	# the time row: position / length, the owner can jump with it, viewers only see it
	a._update_time_row()
	b._update_time_row()
	print("time rows: ", a.time_label.text, " | ", b.time_label.text)
	ok(a.rows["time"].visible and a.time_label.text.ends_with("/ 1:30") and b.time_label.text.ends_with("/ 1:30"), "time row shows the position and the 1:30 length")
	ok(a.time_slider.editable and not b.time_slider.editable, "only the owner can move the time slider")
	var before_jump = a.my_position()
	a._on_time_drag_started()
	a.time_slider.value = before_jump + 20.0
	a._update_time_row()
	ok(abs(a.time_slider.value - (before_jump + 20.0)) < 0.01, "the slider stays where you drag it")
	a._on_time_drag_ended(true)
	ok(abs(a.my_position() - (before_jump + 20.0)) < 1.0, "letting go jumps the film there")
	yield(wait(9.0), "completed")
	ok(b.session != null and abs(b.session.position() - a.session.position()) < 1.5, "the viewer follows the jump")
	ok(T.clock_text(3725) == "1:02:05" and T.clock_text(65) == "1:05", "times over an hour show hours")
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
	yield(wait(2.0), "completed")
	ok(not c.screens.has(1) and c.session == null, "a late joiner sees nothing until tuning in")
	c.tune(1)
	yield(wait(11.0), "completed")
	ok(c.session != null and c.session.state == "playing" and abs(c.session.position() - a.session.position()) < 2.0, "late joiner catches up (%s vs %.1f)" % [c.session.position() if c.session else "none", a.session.position()])
	# a second screen, put up by c
	c.place_distance = 40.0
	c.start_placing()
	c.confirm_placing()
	c.play_link("abcdefghijk")
	a.play_link(id)
	yield(wait(9.0), "completed")
	ok(c.tuned == 3 and not c.screens.has(1), "c watches its own screen now; a's is hidden for c")
	ok(b.screens.has(1) and not b.screens.has(3) and b.watching == 1, "two screens up: b sees only the one it tuned in to")
	ok(b.shows[1]["title"] == "Test film " + id, "owner's film title shared")
	ok(b.playing_count == 2 and a.playing_count == 2, "the button counts 2 screens playing (%d, %d)" % [b.playing_count, a.playing_count])
	b.tune(3)
	yield(wait(9.0), "completed")
	ok(b.watching == 3 and b.session != null and b.session.state == "playing" and b.screens.has(3) and not b.screens.has(1), "switching shows the new screen and hides the old")
	b._update_screen_list()
	var labels = []
	for row in b.screen_list.get_children():
		labels.append([row.get_meta("screen"), row.get_child(1).text])
	ok(labels == [[1, "Tune in"], [3, "Close"]], "list: Close on the one you watch (%s)" % [labels])
	print("line: ", b.screen_list.get_child(1).get_child(0).text)
	c.remove_screen()
	yield(wait(2.0), "completed")
	ok(b.tuned == 0 and b.watching == 0 and b.session == null and b.screens.empty(), "screen taken down: watching nothing")
	ok(b.playing_count == 1, "one taken down: the count drops to 1")
	b.tune(1)
	yield(wait(1.0), "completed")
	b._update_screen_list()
	b.screen_list.get_child(0).get_child(1).emit_signal("pressed")
	yield(wait(1.0), "completed")
	ok(b.tuned == 0 and b.session == null and not b.screens.has(1), "Close stops watching and hides the screen")
	b.tune(1)
	yield(wait(9.0), "completed")
	ok(b.audio != null and b.audio.bus == "MovieTheatre" and AudioServer.get_bus_send(AudioServer.get_bus_index("MovieTheatre")) == "Master", "the film has its own sound channel")
	var music = AudioServer.get_bus_index("Music")
	var fade = AudioServer.get_bus_index("FadeBus")
	AudioServer.set_bus_mute(AudioServer.get_bus_index("DeadBus"), true)     # muted by someone else
	var voice = AudioStreamPlayer3D.new()          # like the speech voice and the campfire: straight to Master
	root.add_child(voice)
	var reel = AudioStreamPlayer3D.new()
	reel.bus = "SFX"
	root.add_child(reel)
	b.mute_box.pressed = true
	yield(wait(1.0), "completed")       # the first scan is spread over frames
	ok(voice.bus == "MovieTheatreQuiet" and reel.bus == "MovieTheatreQuiet" and AudioServer.is_bus_mute(AudioServer.get_bus_index("MovieTheatreQuiet")), "sounds that play straight to Master are silenced too")
	ok(b.audio.bus == "MovieTheatre", "the film is left alone")
	var later = AudioStreamPlayer.new()             # a new speech line while muted
	root.add_child(later)
	ok(later.bus == "MovieTheatreQuiet", "a sound that appears later is silenced at once")
	reel.bus = "SFX"                                 # a script changes it back
	yield(wait(0.8), "completed")
	ok(reel.bus == "MovieTheatreQuiet", "and again if a script changes its channel")
	ok(AudioServer.is_bus_mute(music) and AudioServer.is_bus_mute(fade) and not AudioServer.is_bus_mute(0) and not AudioServer.is_bus_mute(AudioServer.get_bus_index("MovieTheatre")), "Mute other sounds: music and effects off, the film and Master on")
	b.tune(0)
	yield(wait(0.3), "completed")
	ok(not AudioServer.is_bus_mute(music) and not AudioServer.is_bus_mute(fade), "closing the film gives the sounds back")
	ok(voice.bus == "Master" and reel.bus == "SFX" and later.bus == "Master", "every sound gets its own channel back")
	voice.queue_free()
	later.queue_free()
	reel.queue_free()
	ok(AudioServer.is_bus_mute(AudioServer.get_bus_index("DeadBus")), "a channel muted by someone else stays as it was")
	b.tune(1)
	yield(wait(9.0), "completed")
	ok(AudioServer.is_bus_mute(music), "watching again mutes them again")
	# mute already on, then a film starts: the film must still be heard
	b.tune(0)
	yield(wait(0.5), "completed")
	b.tune(1)
	yield(wait(9.0), "completed")
	ok(b.audio != null and b.audio.bus == "MovieTheatre" and not b.quieted.has(b.audio.get_instance_id()), "with mute already on, a new film is still heard")
	b.mute_box.pressed = false
	yield(wait(0.3), "completed")
	ok(not AudioServer.is_bus_mute(music), "unticking gives them back")
	AudioServer.set_bus_mute(AudioServer.get_bus_index("DeadBus"), false)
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
	yield(wait(9.0), "completed")
	# the film is 90 s: run it to its end
	a.seek(86.0 - a.my_position())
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
	ok(b.playing_count == 0, "nothing playing: no number")
	for m in [a, b, c]:
		m._stop_session()
		m.queue_free()
	print("SUMMARY ", passes, " passed, ", fails, " failed")
	quit()

func _watchdog():
	print("FAIL watchdog")
	quit()
