extends SceneTree
var s
var p
var t = 0.0
var began = 0.0
var updates = 0
var cost = 0

class R:
	func resolve(v):
		return {"urls": [v], "title": "test"}

func _init():
	s = load(OS.get_environment("MOD") + "/stream.gd").new()
	p = AudioStreamPlayer.new()
	var g = AudioStreamGenerator.new()
	g.mix_rate = 32000
	g.buffer_length = 0.3
	p.stream = g
	get_root().add_child(p)
	s.open("/tmp/clip90.mp4", 10.0, "/usr/local/bin/ffmpeg", R.new())

func _idle(delta):
	t += delta
	OS.delay_msec(16)
	if s.state == "ready":
		print("ready after %.2f s" % t)
		p.play()
		s.start(p.get_stream_playback())
		began = OS.get_ticks_msec()
	var a = OS.get_ticks_usec()
	s.update(delta)
	cost += OS.get_ticks_usec() - a
	updates += 1
	var wall = (OS.get_ticks_msec() - began) / 1000.0
	if (s.state == "playing" and wall > 10.0) or s.state == "error" or s.state == "ended" or t > 60:
		print("state=%s err=%s wall=%.2f pos=%.2f shown=%d queued=%d/%d avg_update_us=%d" % [s.state, s.error, wall, s.position(), s.shown, s.frames.size(), s.chunks.size(), cost / updates])
		s.close()
		s.join()
		quit()
	return false
