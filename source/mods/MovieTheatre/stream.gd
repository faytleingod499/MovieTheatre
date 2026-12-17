extends Reference

# One playback of one video, from one start time. Two ffmpeg processes send raw picture and raw sound
# to two sockets on this PC; a thread reads them, the main thread shows them.
# state: "loading" -> "ready" (buffered, waiting for start()) -> "playing" -> "ended", or "error".

const W = 640
const H = 360
const FPS = 24
const RATE = 32000
const FRAME_BYTES = W * H * 3
const CHUNK = 1024              # sound frames per chunk
const MAX_FRAMES = 36           # 1.5 s of picture
const MAX_CHUNKS = 64           # 2 s of sound
const TIMEOUT_MS = 45000

var state = "loading"
var error = ""
var title = ""
var start_at = 0.0              # seconds into the video this session began
var shown = 0                   # frames consumed

var ffmpeg_path = ""
var resolver = null             # object with resolve(video) -> {"urls": [..], "title": ".."} or {"error": ".."}
var video = ""
var ua = ""                     # the browser identity yt-dlp used
var duration = 0.0              # seconds; 0 when YouTube doesn't say (live)

var thread = Thread.new()
var lock = Mutex.new()
var abort = false
var frames = []                 # PoolByteArray, one per frame
var chunks = []                 # PoolVector2Array
var video_done = false
var audio_done = false
var pids = []
var frame_bytes_in = 0
var phase = "Asking YouTube for the video"   # for the menu while loading
const RESTART_MS = 2500        # no picture this long after starting ffmpeg: start it again (a good connection shows one within ~1.3 s)
const TRIES = 4

# main thread only
var texture = null
var image = Image.new()
var playback = null
var capacity = 0
var pushed = 0
var free_clock = 0.0            # used when there is no sound, or after it ends
var last_time = 0.0


func open(p_video, p_start, p_ffmpeg, p_resolver):
	video = p_video
	start_at = max(0.0, p_start)
	ffmpeg_path = p_ffmpeg
	resolver = p_resolver
	thread.start(self, "_run")


# never blocks: the thread notices and cleans up by itself
func close():
	abort = true
	_kill()


func finished():
	return not thread.is_alive()


func join():
	if thread.is_active():
		thread.wait_to_finish()


func _kill():
	lock.lock()
	for pid in pids:
		OS.kill(pid)
	pids = []
	lock.unlock()


func _fail(text):
	error = text
	state = "error"


func _listen(server):
	for _i in range(40):
		var port = 40000 + randi() % 20000
		if server.listen(port, "127.0.0.1") == OK:
			return port
	return 0


func _args(url, extra, port):
	var args = ["-v", "error", "-nostdin"]
	if url.begins_with("https://"):
		args += ["-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "5"]
	if ua != "":
		args += ["-user_agent", ua]
	args += ["-ss", "%.2f" % start_at, "-i", url]
	args += extra
	args.append("tcp://127.0.0.1:%d" % port)
	return args


var opened = 0


# two local sockets and two ffmpeg processes feeding them; [] if no port
func _launch(urls):
	var vs = TCP_Server.new()
	var as_ = TCP_Server.new()
	var vp = _listen(vs)
	var ap = _listen(as_)
	if vp == 0 or ap == 0:
		return []
	var scale = "scale=%d:%d:force_original_aspect_ratio=decrease,pad=%d:%d:(ow-iw)/2:(oh-ih)/2,fps=%d" % [W, H, W, H, FPS]
	var vargs = _args(urls[0], ["-an", "-sn", "-vf", scale, "-f", "rawvideo", "-pix_fmt", "rgb24"], vp)
	var aargs = _args(urls[urls.size() - 1], ["-vn", "-sn", "-ac", "1", "-ar", str(RATE), "-f", "s16le"], ap)
	lock.lock()
	if not abort:
		pids.append(OS.execute(ffmpeg_path, vargs, false))
		pids.append(OS.execute(ffmpeg_path, aargs, false))
	lock.unlock()
	return [vs, as_]


func _run(_unused):
	opened = OS.get_ticks_msec()
	var found = resolver.resolve(video)
	if abort:
		return
	if found.has("error"):
		_fail(found["error"])
		return
	title = found["title"]
	var urls = found["urls"]
	ua = found.get("ua", "")
	duration = found.get("duration", 0.0)
	print("[MovieTheatre] %s: YouTube answered in %.1f s" % [video, (OS.get_ticks_msec() - opened) / 1000.0])
	phase = "Starting the stream"
	var servers = _launch(urls)
	if servers.empty():
		_fail("Could not open a local port.")
		return
	var vs = servers[0]
	var as_ = servers[1]
	var tries = 1
	var launched = OS.get_ticks_msec()

	var vc = null
	var ac = null
	var partial = PoolByteArray()
	var sound = PoolByteArray()
	var began = OS.get_ticks_msec()
	while not abort:
		var worked = false
		if vc == null and vs.is_connection_available():
			vc = vs.take_connection()
		if ac == null and as_.is_connection_available():
			ac = as_.take_connection()
		if vc != null and not video_done and frames.size() < MAX_FRAMES:
			var got = vc.get_partial_data(FRAME_BYTES - partial.size())
			if got[1].size() > 0:
				worked = true
				frame_bytes_in += got[1].size()
				partial.append_array(got[1])
				if partial.size() == FRAME_BYTES:
					lock.lock()
					frames.append(partial)
					lock.unlock()
					partial = PoolByteArray()
			elif got[0] != OK:
				video_done = true
		if ac != null and not audio_done and chunks.size() < MAX_CHUNKS:
			var got = ac.get_partial_data(CHUNK * 2 - sound.size())
			if got[1].size() > 0:
				worked = true
				sound.append_array(got[1])
				if sound.size() == CHUNK * 2:
					var out = PoolVector2Array()
					out.resize(CHUNK)
					var peer = StreamPeerBuffer.new()
					peer.data_array = sound
					for i in range(CHUNK):
						var v = peer.get_16() / 32768.0
						out[i] = Vector2(v, v)
					lock.lock()
					chunks.append(out)
					lock.unlock()
					sound = PoolByteArray()
			elif got[0] != OK:
				audio_done = true
		# a video with no sound never connects the second socket
		if ac == null and not audio_done and frames.size() >= MAX_FRAMES / 2 and OS.get_ticks_msec() - launched > 12000:
			audio_done = true
		# the first connection to YouTube's video server sometimes stalls: start ffmpeg again (like Stop and Play)
		if state == "loading" and frame_bytes_in == 0 and OS.get_ticks_msec() - launched > RESTART_MS and tries < TRIES:
			tries += 1
			print("[MovieTheatre] %s: no picture after %.1f s, starting the stream again (try %d)" % [video, RESTART_MS / 1000.0, tries])
			_kill()
			vs.stop()
			as_.stop()
			vc = null
			ac = null
			partial = PoolByteArray()
			sound = PoolByteArray()
			lock.lock()
			chunks.clear()
			lock.unlock()
			audio_done = false
			video_done = false
			servers = _launch(urls)
			if servers.empty():
				_fail("Could not open a local port.")
				break
			vs = servers[0]
			as_ = servers[1]
			launched = OS.get_ticks_msec()
		if frame_bytes_in > 0 and phase == "Starting the stream":
			phase = "Buffering"
			print("[MovieTheatre] %s: picture after %.1f s" % [video, (OS.get_ticks_msec() - launched) / 1000.0])
		if state == "loading":
			if (frames.size() >= MAX_FRAMES / 2 or video_done) and (chunks.size() >= MAX_CHUNKS / 2 or audio_done or ac == null and video_done):
				if frame_bytes_in == 0:
					_fail("No picture came through. The video may be private, live, age-restricted, or past its end.")
					break
				state = "ready"
				print("[MovieTheatre] %s: ready %.1f s after Play" % [video, (OS.get_ticks_msec() - opened) / 1000.0])
			elif OS.get_ticks_msec() - began > TIMEOUT_MS:
				print("[MovieTheatre] %s: timed out (%d picture bytes, %d sound chunks)" % [video, frame_bytes_in, chunks.size()])
				_fail("Timed out waiting for the video.")
				break
		if not worked:
			OS.delay_msec(3)
	_kill()


# --- main thread ---

func start(p_playback):
	playback = p_playback
	if playback != null:
		capacity = playback.get_frames_available()
	state = "playing"


# seconds into the video
func position():
	return start_at + last_time


func _clock(delta):
	if playback != null and pushed > 0 and not (audio_done and chunks.empty()):
		var buffered = max(0, capacity - playback.get_frames_available())
		return max(0.0, float(pushed - buffered) / RATE)
	return last_time + delta


# throw away "seconds" of picture and sound that are already waiting (catching up); returns how much went
func skip(seconds):
	var per_chunk = float(CHUNK) / RATE
	lock.lock()
	var can = float(frames.size()) / FPS
	if not (audio_done and chunks.empty()):
		can = min(can, chunks.size() * per_chunk)
	var n = int(max(0.0, min(seconds, can)) * FPS)
	for _i in range(n):
		frames.pop_front()
	for _i in range(int(min(round(float(n) / FPS / per_chunk), chunks.size()))):
		chunks.pop_front()
	lock.unlock()
	start_at += float(n) / FPS
	return float(n) / FPS


func update(delta):
	if state == "ready" and texture == null and not frames.empty():
		_show(frames[0])
	if state != "playing":
		return
	if playback != null:
		lock.lock()
		while not chunks.empty() and playback.get_frames_available() >= CHUNK:
			playback.push_buffer(chunks.pop_front())
			pushed += CHUNK
		lock.unlock()
	last_time = max(last_time, _clock(delta))
	var due = int(last_time * FPS) + 1
	var frame = null
	lock.lock()
	while shown < due and not frames.empty():
		frame = frames.pop_front()
		shown += 1
	var empty = frames.empty()
	lock.unlock()
	if frame != null:
		_show(frame)
	if video_done and empty and (audio_done and chunks.empty()):
		state = "ended"


func _show(bytes):
	image.create_from_data(W, H, false, Image.FORMAT_RGB8, bytes)
	if texture == null:
		texture = ImageTexture.new()
		texture.create_from_image(image, Texture.FLAG_FILTER)
	else:
		texture.set_data(image)
