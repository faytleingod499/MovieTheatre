# The real download from GitHub with its checksums. Needs curl.exe and tar.exe on PATH (Windows has them).
extends SceneTree
var t
var last = ""

func _init():
	t = load("res://mods/MovieTheatre/tools.gd").new()
	t.download()

func _idle(_delta):
	OS.delay_msec(200)
	if t.progress != last:
		last = t.progress
		print(last)
	if not t.downloading():
		t.join()
		print("installed=", t.installed(), " error=", t.error)
		quit()
	return false
