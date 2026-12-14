# The real download from GitHub with its checksums. Needs curl.exe and tar.exe on PATH (Windows has them).
extends SceneTree
var t
var last = ""
var step = 0
var fails = 0

func _init():
	t = load("res://mods/MovieTheatre/tools.gd").new()
	if OS.get_environment("MT_NO_VERIFY") != "":
		t.verify_tls = false     # the sandbox proxy re-signs HTTPS with a CA the game can't check
	t.download()

func ok(c, what):
	print(("ok " if c else "FAIL ") + what)
	if not c:
		fails += 1

func _idle(_delta):
	OS.delay_msec(200)
	if t.progress != last:
		last = t.progress
		print(last)
	if t.downloading():
		return false
	t.join()
	var exe = t.DIR + "/bin/yt-dlp.exe"
	if step == 0:
		ok(t.installed() and t.error == "", "installed")
		ok(not t.needs_check(), "fresh yt-dlp needs no check")
		# make yt-dlp outdated and the check due
		var f = File.new()
		f.open(exe, File.WRITE); f.store_string("old"); f.close()
		f.open(t.STAMP, File.WRITE); f.store_string("1"); f.close()
		ok(t.needs_check(), "check due after 3 days")
		t.download()
	elif step == 1:
		ok(_size(exe) > 1000000 and not t.needs_check(), "outdated yt-dlp replaced")
		var f = File.new()
		f.open(t.STAMP, File.WRITE); f.store_string("1"); f.close()
		var before = File.new().get_modified_time(exe)
		OS.delay_msec(1100)
		t.download(true)
		set_meta("before", before)
	elif step == 2:
		ok(File.new().get_modified_time(exe) == get_meta("before") and not t.needs_check(), "current yt-dlp left alone")
		print("SUMMARY fails ", fails)
		quit()
	step += 1
	return false

func _size(path):
	var f = File.new()
	if f.open(path, File.READ) != OK:
		return 0
	var n = f.get_len()
	f.close()
	return n
