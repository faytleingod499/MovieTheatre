# the first connection to the video server stalls: the stream must start ffmpeg again by itself
extends SceneTree
var s
var t = 0.0
class R:
	func resolve(_v):
		return {"urls": ["http://127.0.0.1:8765/clip.mp4"], "title": "stall", "ua": "TestBrowser/1.0 (MovieTheatre)"}
func _init():
	s = load("res://mods/MovieTheatre/stream.gd").new()
	s.open("abcdefghijk", 0.0, "/usr/local/bin/ffmpeg", R.new())
func _idle(delta):
	t += delta
	OS.delay_msec(20)
	if s.state != "loading" or t > 40:
		print(("ok" if s.state == "ready" and t > 5 and t < 9 else "FAIL") + " stalled first try recovers by itself: state %s after %.1f s, phase %s" % [s.state, t, s.phase])
		s.close()
		s.join()
		quit()
	return false
