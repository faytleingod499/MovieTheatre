extends Reference

# The three helper programs, fetched once from their makers' own GitHub releases into
# user://movietheatre, checked against the published SHA-256, and the question "what are the real
# picture and sound addresses of this YouTube video?"

const DIR = "user://movietheatre"
const DOWNLOADS = [
	{"name": "yt-dlp", "exe": "yt-dlp.exe",
		"url": "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe",
		"sums": "https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS"},
	{"name": "Deno", "exe": "deno.exe",
		"url": "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip",
		"sums": "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip.sha256sum"},
	{"name": "ffmpeg", "exe": "ffmpeg.exe",
		"url": "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-lgpl.zip",
		"sums": "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/checksums.sha256"},
]
const CACHE_SECONDS = 3600
const STAMP = DIR + "/ytdlp_checked"
const CHECK_EVERY = 3 * 86400     # look for a newer yt-dlp every 3 days

var progress = ""
var error = ""
var thread = Thread.new()
var lock = Mutex.new()
var cache = {}


func bin_path(exe):
	return ProjectSettings.globalize_path(DIR + "/bin/" + exe)


func ffmpeg():
	return bin_path("ffmpeg.exe")


func installed():
	var f = File.new()
	for d in DOWNLOADS:
		if not f.file_exists(DIR + "/bin/" + d["exe"]):
			return false
	return true


func downloading():
	return thread.is_alive()


# installs what is missing, then looks for a newer yt-dlp when it is due (or when asked: force_check)
func download(force_check = false):
	if downloading():
		return
	if thread.is_active():
		thread.wait_to_finish()
	error = ""
	progress = "Starting..."
	thread.start(self, "_download", force_check)


# true when it's time to look for a newer yt-dlp
func needs_check():
	var f = File.new()
	if f.open(STAMP, File.READ) != OK:
		return true
	var at = f.get_as_text().strip_edges()
	f.close()
	return not at.is_valid_integer() or OS.get_unix_time() - int(at) > CHECK_EVERY


func _stamp():
	var f = File.new()
	if f.open(STAMP, File.WRITE) == OK:
		f.store_string(str(OS.get_unix_time()))
		f.close()


func join():
	if thread.is_active():
		thread.wait_to_finish()


func _system(exe):
	var root = OS.get_environment("SystemRoot")
	return root + "\\System32\\" + exe if root != "" else exe


func _fetch(url, to):
	var out = []
	var code = OS.execute(_system("curl.exe"), ["-sSL", "--fail", "--proto", "=https", "-o", ProjectSettings.globalize_path(to), url], true, out, true)
	return code == 0


# the published hash for a file: the line that names it, or the only hash in the file
static func expected_hash(text, file_name):
	var re = RegEx.new()
	re.compile("\\b[0-9a-fA-F]{64}\\b")
	for line in text.split("\n"):
		var words = line.strip_edges().split(" ", false)
		if words.size() >= 2 and words[words.size() - 1].trim_prefix("*") == file_name:
			var m = re.search(words[0])
			if m != null:
				return m.get_string().to_lower()
	var all = re.search_all(text)
	return all[0].get_string().to_lower() if all.size() == 1 else ""


func _find(folder, name):
	var dir = Directory.new()
	if dir.open(folder) != OK:
		return ""
	dir.list_dir_begin(true)
	var item = dir.get_next()
	while item != "":
		var path = folder + "/" + item
		if dir.current_is_dir():
			var deeper = _find(path, name)
			if deeper != "":
				return deeper
		elif item == name:
			return path
		item = dir.get_next()
	return ""


func _download(force_check):
	var dir = Directory.new()
	dir.make_dir_recursive(DIR + "/bin")
	dir.make_dir_recursive(DIR + "/tmp")
	var i = 0
	for d in DOWNLOADS:
		i += 1
		if File.new().file_exists(DIR + "/bin/" + d["exe"]):
			continue
		progress = "Downloading %s (%d of %d)..." % [d["name"], i, DOWNLOADS.size()]
		var file_name = d["url"].get_file()
		var local = DIR + "/tmp/" + file_name
		var sums = local + ".sums"
		if not _fetch(d["url"], local) or not _fetch(d["sums"], sums):
			error = "Could not download %s. Trying again soon." % d["name"]
			print("[MovieTheatre] ", error)
			return
		var f = File.new()
		f.open(sums, File.READ)
		var want = expected_hash(f.get_as_text(), file_name)
		f.close()
		if want == "" or File.new().get_sha256(local) != want:
			dir.remove(local)
			error = "%s did not match its published checksum, so it was thrown away. Trying again soon." % d["name"]
			print("[MovieTheatre] ", error)
			return
		if file_name.ends_with(".zip"):
			progress = "Unpacking %s..." % d["name"]
			var out = []
			var unpacked = DIR + "/tmp/" + file_name.get_basename()
			dir.make_dir_recursive(unpacked)
			OS.execute(_system("tar.exe"), ["-xf", ProjectSettings.globalize_path(local), "-C", ProjectSettings.globalize_path(unpacked)], true, out, true)
			var found = _find(unpacked, d["exe"])
			if found == "" or dir.rename(found, DIR + "/bin/" + d["exe"]) != OK:
				error = "Could not unpack %s. Trying again soon." % d["name"]
				print("[MovieTheatre] ", error)
				return
			_remove_tree(unpacked)
			dir.remove(local)
		else:
			dir.rename(local, DIR + "/bin/" + d["exe"])
		dir.remove(sums)
		if d["exe"] == "yt-dlp.exe":
			_stamp()
		print("[MovieTheatre] installed ", d["name"])
	if force_check or needs_check():
		progress = "Checking for a newer yt-dlp..."
		_refresh_ytdlp()
	progress = "Ready."


# replaces yt-dlp when its makers have published a different one; a failure leaves the old one working
func _refresh_ytdlp():
	var d = DOWNLOADS[0]
	var dir = Directory.new()
	var exe = DIR + "/bin/yt-dlp.exe"
	var sums = DIR + "/tmp/yt-dlp.sums"
	if not _fetch(d["sums"], sums):
		print("[MovieTheatre] could not check for a newer yt-dlp")
		return
	var f = File.new()
	f.open(sums, File.READ)
	var want = expected_hash(f.get_as_text(), "yt-dlp.exe")
	f.close()
	dir.remove(sums)
	if want == "":
		return
	if File.new().get_sha256(exe) == want:
		_stamp()
		return
	progress = "Updating yt-dlp..."
	var fresh = DIR + "/tmp/yt-dlp.exe"
	if not _fetch(d["url"], fresh) or File.new().get_sha256(fresh) != want:
		dir.remove(fresh)
		print("[MovieTheatre] yt-dlp update failed, keeping the old one")
		return
	var old = DIR + "/bin/yt-dlp.old.exe"
	dir.remove(old)
	if dir.rename(exe, old) != OK:
		dir.remove(fresh)       # in use right now: next time
		return
	if dir.rename(fresh, exe) != OK:
		dir.rename(old, exe)
		return
	dir.remove(old)
	lock.lock()
	cache.clear()
	lock.unlock()
	_stamp()
	print("[MovieTheatre] yt-dlp updated")


func _remove_tree(folder):
	var dir = Directory.new()
	if dir.open(folder) != OK:
		return
	dir.list_dir_begin(true)
	var item = dir.get_next()
	while item != "":
		var path = folder + "/" + item
		if dir.current_is_dir():
			_remove_tree(path)
		else:
			dir.remove(path)
		item = dir.get_next()
	dir.list_dir_end()
	dir.remove(folder)


# --- links ---

# the 11 character id out of a YouTube link (or a bare id), "" for anything else. Nothing but that id
# is ever handed to a program or sent to other players.
static func video_id(text):
	var t = str(text).strip_edges()
	var bare = RegEx.new()
	bare.compile("^[A-Za-z0-9_-]{11}$")
	if bare.search(t) != null:
		return t
	var link = RegEx.new()
	link.compile("^(?:https?://)?(?:www\\.|m\\.|music\\.)?(?:youtube\\.com/(?:watch\\?(?:[^ #]*&)?v=|shorts/|live/|embed/)|youtu\\.be/)([A-Za-z0-9_-]{11})(?:[?&#/][^ ]*)?$")
	var m = link.search(t)
	return m.get_string(1) if m != null else ""


static func safe_url(url):
	return url.begins_with("https://") and url.find(" ") < 0 and url.find("\"") < 0 and url.find("\\") < 0


static func parse_output(text):
	var title = ""
	var urls = []
	for line in text.split("\n"):
		var l = line.strip_edges()
		if l.begins_with("TITLE:"):
			title = l.substr(6)
		elif safe_url(l):
			urls.append(l)
	if urls.empty():
		return {"error": _short_error(text)}
	return {"title": title, "urls": urls}


static func _short_error(text):
	for line in text.split("\n"):
		if line.begins_with("ERROR:"):
			return line.substr(6).strip_edges().left(140)
	return "YouTube did not give a playable video. Try updating the helpers."


# called from a playback thread
func resolve(video):
	if video_id(video) != video:
		return {"error": "That is not a YouTube video."}
	lock.lock()
	var known = cache.get(video)
	lock.unlock()
	if known != null and OS.get_unix_time() - known["at"] < CACHE_SECONDS:
		return known["found"]
	var args = ["--ignore-config", "--no-playlist", "--no-warnings", "--js-runtimes", "deno:" + bin_path("deno.exe"),
		"-f", "bv*[height<=480][protocol^=http]+ba[protocol^=http]/b[height<=480]",
		"--print", "TITLE:%(title)s", "--print", "urls",
		"https://www.youtube.com/watch?v=" + video]
	var out = []
	OS.execute(bin_path("yt-dlp.exe"), args, true, out, true)
	var found = parse_output(out[0] if not out.empty() else "")
	if not found.has("error"):
		lock.lock()
		cache[video] = {"at": OS.get_unix_time(), "found": found}
		lock.unlock()
	return found
