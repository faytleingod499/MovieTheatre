# frame cost of the mod during playback on the real map with 12 players, mute off / first scan / after (1.7.2: all about 2 ms)
extends SceneTree
var m
var worst = 0
var total = 0
var n = 0
var t0
var phase = 0
func _init():
	call_deferred("run")
func run():
	var map = load("res://Scenes/Map/main_map.tscn").instance()
	root.add_child(map)
	for i in range(12):
		root.add_child(load("res://Scenes/Entities/Player/player.tscn").instance())
	yield(create_timer(0.5), "timeout")
	var feet = load(OS.get_environment("TESTS") + "/e_mt.gd").Feet.new()
	feet.owner_id = 1
	root.add_child(feet)
	feet.add_to_group("player")
	m = load(OS.get_environment("TESTS") + "/client.gd").new()
	m.me = 1
	m.feet = feet
	root.add_child(m)
	m.set_process(false)
	m.start_placing()
	m.confirm_placing()
	m.play_link("dQw4w9WgXcQ")
	t0 = OS.get_ticks_msec()
func _idle(d):
	if m == null:
		return false
	OS.delay_msec(10)
	var a = OS.get_ticks_usec()
	m._process(d)
	var c = OS.get_ticks_usec() - a
	var el = OS.get_ticks_msec() - t0
	if el > 8000:
		worst = max(worst, c); total += c; n += 1
	if el > 20000 and phase == 0:
		print("mute off: worst frame %.1f ms, average %.2f ms, playing %s" % [worst / 1000.0, total / 1000.0 / n, m.session.state if m.session else "-"])
		worst = 0; total = 0; n = 0; phase = 1
		m.mute_box.pressed = true
	if el > 24000 and phase == 1:
		print("mute on, first scan: worst frame %.1f ms" % (worst / 1000.0))
		worst = 0; total = 0; n = 0; phase = 2
	if el > 38000 and phase == 2:
		print("mute on, after: worst frame %.1f ms, average %.2f ms, silenced %d sounds" % [worst / 1000.0, total / 1000.0 / n, m.quieted.size()])
		m._stop_session()
		quit()
	return false
