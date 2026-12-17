extends Reference

# The three helper programs, fetched once from their makers' own GitHub releases into
# user://movietheatre, checked against the published SHA-256, and the question "what are the real
# picture and sound addresses of this YouTube video?"

const DIR = "user://movietheatre"
const DOWNLOADS = [
	# the unpacked build: the single-file yt-dlp.exe unpacks itself at each start, and that step's safety
	# check fails under Proton/Wine ("unexpected name of application's home directory")
	{"name": "yt-dlp", "exe": "yt-dlp/yt-dlp.exe", "tree": "yt-dlp",
		"url": "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_win.zip",
		"sums": "https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS"},
	{"name": "Deno", "exe": "deno.exe",
		"url": "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip",
		"sums": "https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip.sha256sum"},
	{"name": "ffmpeg", "exe": "ffmpeg.exe",
		"url": "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-lgpl.zip",
		"sums": "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/checksums.sha256"},
]
const YTDLP = "yt-dlp/yt-dlp.exe"
const YTDLP_HASH = DIR + "/bin/yt-dlp/zip.sha256"   # which release is installed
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


var why = ""            # the last download/unpack problem, for the log
var verify_tls = true   # tests behind an intercepting proxy turn this off; the mod never does


# download with the game's own HTTPS; if that fails, Windows' curl.exe. Never a shell.
func _fetch(url, to):
	var label = progress
	if _http_get(url, to, label):
		return true
	var first = why
	var out = []
	var code = OS.execute(_system("curl.exe"), ["-sSL", "--fail", "--proto", "=https", "--ssl-no-revoke", "-o", ProjectSettings.globalize_path(to), url], true, out, true)
	if code == 0 and File.new().file_exists(to):
		print("[MovieTheatre] downloaded with curl.exe after: ", first)
		return true
	why = "%s; curl.exe: exit %d %s" % [first, code, (out[0] if not out.empty() else "").strip_edges().left(160)]
	print("[MovieTheatre] download failed: ", url.get_file(), ": ", why)
	return false


static func _split_url(url):
	if not url.begins_with("https://"):
		return null
	var rest = url.substr(8)
	var slash = rest.find("/")
	var host = rest if slash < 0 else rest.left(slash)
	var path = "/" if slash < 0 else rest.substr(slash)
	return [host, path]


func _proxy(client):
	# only used where the system sets one in the environment (testing, some networks)
	var p = OS.get_environment("HTTPS_PROXY")
	if p == "":
		p = OS.get_environment("https_proxy")
	if p.begins_with("http://"):
		var hp = p.substr(7).trim_suffix("/").split(":")
		if hp.size() == 2 and hp[1].is_valid_integer():
			client.set_https_proxy(hp[0], int(hp[1]))


func _http_get(url, to, label):
	for _hop in range(8):
		var parts = _split_url(url)
		if parts == null:
			why = "bad address"
			return false
		var client = HTTPClient.new()
		client.read_chunk_size = 65536
		_proxy(client)
		if client.connect_to_host(parts[0], 443, true, verify_tls) != OK:
			why = "could not connect to " + parts[0]
			return false
		var began = OS.get_ticks_msec()
		while client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
			client.poll()
			OS.delay_msec(10)
			if OS.get_ticks_msec() - began > 30000:
				why = "timed out connecting to " + parts[0]
				return false
		if client.get_status() != HTTPClient.STATUS_CONNECTED:
			why = "%s to %s" % [["disconnected", "resolving", "cannot resolve", "connecting", "cannot connect", "connected", "requesting", "body", "connection error", "SSL handshake error"][client.get_status()], parts[0]]
			return false
		if client.request(HTTPClient.METHOD_GET, parts[1], ["User-Agent: MovieTheatre", "Accept: */*"]) != OK:
			why = "request failed"
			return false
		while client.get_status() == HTTPClient.STATUS_REQUESTING:
			client.poll()
			OS.delay_msec(5)
		if not client.has_response():
			why = "no answer from " + parts[0]
			return false
		var code = client.get_response_code()
		var headers = client.get_response_headers_as_dictionary()
		if code in [301, 302, 303, 307, 308]:
			var next = ""
			for k in headers:
				if str(k).to_lower() == "location":
					next = str(headers[k])
			if not next.begins_with("https://"):
				why = "bad redirect"
				return false
			url = next
			client.close()
			continue
		if code != 200:
			why = "HTTP %d from %s" % [code, parts[0]]
			return false
		var total = client.get_response_body_length()
		var f = File.new()
		if f.open(to, File.WRITE) != OK:
			why = "cannot write " + to
			return false
		var got = 0
		var quiet = OS.get_ticks_msec()
		while client.get_status() == HTTPClient.STATUS_BODY:
			client.poll()
			var chunk = client.read_response_body_chunk()
			if chunk.size() > 0:
				f.store_buffer(chunk)
				got += chunk.size()
				quiet = OS.get_ticks_msec()
				if total > 1000000:
					progress = "%s %d%%" % [label, int(100.0 * got / total)]
			else:
				if OS.get_ticks_msec() - quiet > 60000:
					f.close()
					why = "download stalled"
					return false
				OS.delay_msec(2)
		f.close()
		progress = label
		if total >= 0 and got != total:
			why = "download cut off (%d of %d bytes)" % [got, total]
			return false
		return true
	why = "too many redirects"
	return false


# one file out of a .zip, by name (in any folder), with the game's own inflate; false if it can't
func _unzip_one(zip_path, wanted, out_path):
	return _unzip(zip_path, wanted, out_path)


# everything in a .zip into a folder
func _unzip_tree(zip_path, out_dir):
	return _unzip(zip_path, "", out_dir)


func _unzip(zip_path, wanted, out):
	var f = File.new()
	if f.open(zip_path, File.READ) != OK:
		why = "cannot open the zip"
		return false
	var size = f.get_len()
	var tail = int(min(size, 70000))
	f.seek(size - tail)
	var end = f.get_buffer(tail)
	var at = -1
	for i in range(tail - 22, -1, -1):
		if end[i] == 0x50 and end[i + 1] == 0x4b and end[i + 2] == 5 and end[i + 3] == 6:
			at = size - tail + i
			break
	if at < 0:
		why = "not a zip"
		f.close()
		return false
	f.seek(at + 10)
	var count = f.get_16()
	f.seek(at + 16)
	var cd = f.get_32()
	f.seek(cd)
	var dir = Directory.new()
	var written = 0
	for _i in range(count):
		if f.get_32() != 0x02014b50:
			break
		f.seek(f.get_position() + 6)
		var method = f.get_16()
		f.seek(f.get_position() + 4)
		var crc = f.get_32()
		var csize = f.get_32()
		var usize = f.get_32()
		var nlen = f.get_16()
		var elen = f.get_16()
		var clen = f.get_16()
		f.seek(f.get_position() + 8)
		var local = f.get_32()
		var name = f.get_buffer(nlen).get_string_from_utf8()
		var next = f.get_position() + elen + clen
		var target = ""
		if wanted == "":
			# never outside the folder
			if name.begins_with("/") or name.find("\\") >= 0 or name.find(":") >= 0 or Array(name.split("/")).has(".."):
				why = "unsafe name in the zip"
				f.close()
				return false
			if name.ends_with("/"):
				dir.make_dir_recursive(out + "/" + name)
				f.seek(next)
				continue
			target = out + "/" + name
			dir.make_dir_recursive(target.get_base_dir())
		elif name == wanted or name.ends_with("/" + wanted):
			target = out
		if target == "":
			f.seek(next)
			continue
		if csize == 0xffffffff or usize == 0xffffffff or not method in [0, 8]:
			why = "zip entry not supported"
			f.close()
			return false
		f.seek(local + 26)
		var ln = f.get_16()
		var le = f.get_16()
		f.seek(local + 30 + ln + le)
		var data = f.get_buffer(csize)
		if method == 8:
			# raw deflate, wrapped as gzip so the game's zlib can open it (the zip gives the CRC and size)
			var gz = PoolByteArray([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff])
			gz.append_array(data)
			var trailer = StreamPeerBuffer.new()
			trailer.put_32(crc)
			trailer.put_32(usize)
			gz.append_array(trailer.data_array)
			data = gz.decompress(usize, File.COMPRESSION_GZIP) if usize > 0 else PoolByteArray()
		if data.size() != usize:
			why = "could not inflate " + name
			f.close()
			return false
		var w = File.new()
		if w.open(target, File.WRITE) != OK:
			why = "cannot write " + target
			f.close()
			return false
		w.store_buffer(data)
		w.close()
		written += 1
		if wanted != "":
			f.close()
			return true
		f.seek(next)
	f.close()
	if wanted != "":
		why = wanted + " not in the zip"
		return false
	if written == 0:
		why = "empty zip"
		return false
	return true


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
			error = "Could not download %s (%s). Trying again soon." % [d["name"], why]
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
		if d.has("tree"):
			progress = "Unpacking %s..." % d["name"]
			if not _install_tree(local, d["tree"], d["exe"].get_file(), want):
				dir.remove(local)
				error = "Could not unpack %s (%s). Trying again soon." % [d["name"], why]
				print("[MovieTheatre] ", error)
				return
			dir.remove(local)
		elif file_name.ends_with(".zip"):
			progress = "Unpacking %s..." % d["name"]
			var done = _unzip_one(local, d["exe"], DIR + "/tmp/" + d["exe"]) and dir.rename(DIR + "/tmp/" + d["exe"], DIR + "/bin/" + d["exe"]) == OK
			if not done:
				# fall back to Windows' tar.exe
				var first = why
				var out = []
				var unpacked = DIR + "/tmp/" + file_name.get_basename()
				dir.make_dir_recursive(unpacked)
				OS.execute(_system("tar.exe"), ["-xf", ProjectSettings.globalize_path(local), "-C", ProjectSettings.globalize_path(unpacked)], true, out, true)
				var found = _find(unpacked, d["exe"])
				done = found != "" and dir.rename(found, DIR + "/bin/" + d["exe"]) == OK
				_remove_tree(unpacked)
				if not done:
					why = first
			if not done:
				dir.remove(local)
				error = "Could not unpack %s (%s). Trying again soon." % [d["name"], why]
				print("[MovieTheatre] ", error)
				return
			dir.remove(local)
		else:
			dir.rename(local, DIR + "/bin/" + d["exe"])
		dir.remove(sums)
		if d["name"] == "yt-dlp":
			_stamp()
			# the single-file yt-dlp of 1.0–1.4.2
			dir.remove(DIR + "/bin/yt-dlp.exe")
			dir.remove(DIR + "/bin/yt-dlp.old.exe")
		print("[MovieTheatre] installed ", d["name"])
	if force_check or needs_check():
		progress = "Checking for a newer yt-dlp..."
		_refresh_ytdlp()
	progress = "Ready."


# a whole zip into bin/<folder>, through tmp/<folder>, replacing an older copy; remembers the zip's hash
func _install_tree(zip_path, folder, exe, zip_hash):
	var dir = Directory.new()
	var fresh = DIR + "/tmp/" + folder
	_remove_tree(fresh)
	dir.make_dir_recursive(fresh)
	if not _unzip_tree(zip_path, fresh):
		var first = why
		var out = []
		OS.execute(_system("tar.exe"), ["-xf", ProjectSettings.globalize_path(zip_path), "-C", ProjectSettings.globalize_path(fresh)], true, out, true)
		if not File.new().file_exists(fresh + "/" + exe):
			why = first
			_remove_tree(fresh)
			return false
	if not File.new().file_exists(fresh + "/" + exe):
		why = exe + " not in the zip"
		_remove_tree(fresh)
		return false
	var f = File.new()
	if f.open(fresh + "/zip.sha256", File.WRITE) == OK:
		f.store_string(zip_hash)
		f.close()
	var target = DIR + "/bin/" + folder
	var old = DIR + "/bin/" + folder + ".old"
	_remove_tree(old)
	if dir.dir_exists(target) and dir.rename(target, old) != OK:
		why = "the old copy is in use"
		_remove_tree(fresh)
		return false
	if dir.rename(fresh, target) != OK:
		dir.rename(old, target)
		why = "could not move it into place"
		_remove_tree(fresh)
		return false
	_remove_tree(old)
	return true


# replaces yt-dlp when its makers have published a different one; a failure leaves the old one working
func _refresh_ytdlp():
	var d = DOWNLOADS[0]
	var dir = Directory.new()
	var file_name = d["url"].get_file()
	var sums = DIR + "/tmp/yt-dlp.sums"
	if not _fetch(d["sums"], sums):
		print("[MovieTheatre] could not check for a newer yt-dlp")
		return
	var f = File.new()
	f.open(sums, File.READ)
	var want = expected_hash(f.get_as_text(), file_name)
	f.close()
	dir.remove(sums)
	if want == "":
		return
	var have = ""
	if f.open(YTDLP_HASH, File.READ) == OK:
		have = f.get_as_text().strip_edges()
		f.close()
	if have == want:
		_stamp()
		return
	progress = "Updating yt-dlp..."
	var local = DIR + "/tmp/" + file_name
	if not _fetch(d["url"], local) or File.new().get_sha256(local) != want or not _install_tree(local, d["tree"], d["exe"].get_file(), want):
		dir.remove(local)
		print("[MovieTheatre] yt-dlp update failed, keeping the old one (", why, ")")
		return
	dir.remove(local)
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


# the browser identity yt-dlp used; ffmpeg must send the same one, or YouTube's video servers can stall it
const DEFAULT_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"


static func safe_header(value):
	var v = str(value)
	if v.length() < 1 or v.length() > 300:
		return false
	for c in v:
		var o = c.ord_at(0)
		if o < 32 or o > 126 or c == "\"" or c == "\\":
			return false
	return true


static func parse_output(text):
	var title = ""
	var urls = []
	var ua = DEFAULT_UA
	var duration = 0.0
	for line in text.split("\n"):
		var l = line.strip_edges()
		if l.begins_with("TITLE:"):
			title = l.substr(6)
		elif l.begins_with("DURATION:"):
			var d = l.substr(9)
			if d.is_valid_float() and float(d) > 0 and float(d) < 360000:
				duration = float(d)
		elif l.begins_with("HEADERS:"):
			var parsed = JSON.parse(l.substr(8))
			if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY and safe_header(parsed.result.get("User-Agent", "")):
				ua = parsed.result["User-Agent"]
		elif safe_url(l):
			urls.append(l)
	if urls.empty():
		return {"error": _short_error(text)}
	return {"title": title, "urls": urls, "ua": ua, "duration": duration}


static func _short_error(text):
	for line in text.split("\n"):
		if line.begins_with("ERROR:"):
			return line.substr(6).strip_edges().left(140)
	return "YouTube didn't give a playable video. The details are in the game's log."


# any video YouTube offers, smallest fuss first: separate picture+sound over plain https, then a single
# file, then HLS streams (ffmpeg reads those too)
const FORMATS = "bv*[height<=480][protocol^=http]+ba[protocol^=http]/b[height<=480][protocol^=http]/bv*[height<=480]+ba/b[height<=480]/b"
var deno_checked = false


func _ytdlp(video, with_deno):
	var args = ["--ignore-config", "--no-playlist", "--no-warnings", "--socket-timeout", "15"]
	if with_deno:
		args += ["--js-runtimes", "deno:" + bin_path("deno.exe")]
	else:
		args.append("--no-js-runtimes")
	args += ["-f", FORMATS, "--print", "TITLE:%(title)s", "--print", "DURATION:%(duration)s", "--print", "HEADERS:%(requested_formats.0.http_headers,http_headers)j", "--print", "urls", "https://www.youtube.com/watch?v=" + video]
	var out = []
	var code = OS.execute(bin_path(YTDLP), args, true, out, true)
	var text = out[0] if not out.empty() else ""
	var found = parse_output(text)
	if found.has("error"):
		print("[MovieTheatre] yt-dlp %s Deno failed for %s (exit %d): %s" % ["with" if with_deno else "without", video, code, text.strip_edges().replace("\r", "").replace("\n", " | ").left(700)])
		if with_deno and not deno_checked:
			deno_checked = true
			var d = []
			var dc = OS.execute(bin_path("deno.exe"), ["--version"], true, d, true)
			print("[MovieTheatre] deno --version (exit %d): %s; wine: %s" % [dc, (d[0] if not d.empty() else "").strip_edges().replace("\n", " | ").left(200), "yes" if wine() else "no"])
	elif not with_deno:
		print("[MovieTheatre] video found without Deno")
	return found


static func wine():
	return File.new().file_exists("C:/windows/system32/winecfg.exe") or OS.get_environment("WINEPREFIX") != "" or OS.get_environment("STEAM_COMPAT_DATA_PATH") != ""


# called from a playback thread
func resolve(video):
	if video_id(video) != video:
		return {"error": "That is not a YouTube video."}
	lock.lock()
	var known = cache.get(video)
	lock.unlock()
	if known != null and OS.get_unix_time() - known["at"] < CACHE_SECONDS:
		return known["found"]
	var found = _ytdlp(video, true)
	if found.has("error"):
		# Deno may not run (seen under Proton/Wine): YouTube still gives some videos without it
		var second = _ytdlp(video, false)
		if not second.has("error"):
			found = second
	if not found.has("error"):
		lock.lock()
		cache[video] = {"at": OS.get_unix_time(), "found": found}
		lock.unlock()
	return found
