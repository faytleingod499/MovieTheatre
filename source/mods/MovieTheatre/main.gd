extends Node

# Movie Theatre
# Place a drive-in screen (menu: the clapper button or M). Only you control what your screen plays.
#
# Everything goes through your own Steam lobby member data ("movietheatre"), so it works on any server
# and nobody can speak for anybody else:
#   1;<x>;<y>;<z>;<yaw>;<width>;<zone>;<zone owner>;<video id>;<n|l|p|s>;<seconds>;<seq>;<title>
# n nothing, l loading (hold at <seconds>), p playing (<seconds> was true when written), s paused.
# <seq> goes up with every write, so a reader knows when <seconds> is new. Players' clocks are never
# compared. Players without the mod see nothing.

const VERSION = "1.9.0"
const KEY = "movietheatre"
const Tools = preload("res://mods/MovieTheatre/tools.gd")
const Stream = preload("res://mods/MovieTheatre/stream.gd")
const Screen = preload("res://mods/MovieTheatre/screen.gd")
const POPUP_ID = "MOVIETHEATRE"
const MENU_KEY = KEY_M
const CONFIG_PATH = "user://movietheatre.json"
const LEAD = 7.0             # a viewer starts this far ahead and waits, to cover loading
const DRIFT = 5.0            # further out than this and the viewer starts over
const REPEAT = 4.0           # how often the owner says where the film is
const MIN_WIDTH = 6.0
const MAX_WIDTH = 24.0
const MAX_SECONDS = 86400.0

var tools = Tools.new()
var steam = null
var clock = 0.0

# mine
var mine = null              # {"pos": Vector3, "yaw", "width", "zone", "zone_owner", "video", "state", "at", "since"}
var seq = 0
var next_write = 0.0
var dirty = false

# everyone's, me included: id -> parsed + "seen" (my clock when "seq" changed)
var shows = {}
var screens = {}             # id -> Screen node
var next_read = 0.0

# what I'm watching
var watching = 0
var session = null
var session_video = ""
var session_started_for = 0.0
var retired = []
var audio = null
var failed = {}              # "id:video" -> time to try again
var volume = 1.0            # 0 to 2 (0% to 200%)
var volume_label
const BUS = "MovieTheatre"
var mute_others = false      # the player's choice
var muted = []               # the buses I muted (names), to give back exactly those
const QUIET = "MovieTheatreQuiet"
var quieted = {}             # instance id -> [weakref to a sound player, its own bus]: every sound but the film
var next_quiet_scan = 0.0
var check_keys = []
var quiet_stack = []         # the first scan of the whole game, done a little each frame
const SCAN_BUDGET_USEC = 2000
var mute_box
var tuned = 0                # the owner of the screen I'm watching; 0: none
var list_ids = []            # what the Screens list was last built from
var button_spot = Vector2(96, 330)
var next_tools_try = 3.0     # helpers: first look a few seconds after the game starts
var ytdlp_rechecked = false  # a video failed: look for a newer yt-dlp once

# placing
var ghost = null
var place_distance = 18.0
var place_turn = 0.0
var place_width = 12.0
var grab_at = null           # the ground or water under the mouse while placing (like Plushie's Grab and move)

# the menu
var layer
var button
var menu
var status
var link
var rows = {}
var toast
var toast_until = 0.0
var volume_slider
var time_slider
var time_label
var time_dragging = false
var durations = {}           # video id -> length in seconds, from yt-dlp
var screen_list
var themed = false
var locked_hud = null
var btn_hover = false
var playing_count = 0        # screens in my zone with a film playing: the number on the button
var badge_font = null
var btn_pressed = false
var btn_dragging = false
var press_pos = Vector2()
var drag_offset = Vector2()


func _ready():
	randomize()
	pause_mode = Node.PAUSE_MODE_PROCESS
	if Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
	_load_config()
	_build_ui()
	print("[MovieTheatre] version ", VERSION, "; wine: ", "yes" if Tools.wine() else "no")


func _exit_tree():
	_set_muted(false)
	_stop_session()
	for s in retired:
		s.join()
	tools.join()


# --- the game around us ---

func _my_player():
	var list = get_tree().get_nodes_in_group("controlled_player")
	return list[0] if not list.empty() and is_instance_valid(list[0]) else null


func _network():
	return get_node_or_null("/root/Network")


func _lobby():
	var net = _network()
	if net != null and not net.PLAYING_OFFLINE and net.STEAM_LOBBY_ID > 0:
		return net.STEAM_LOBBY_ID
	return 0


func _my_id():
	var net = _network()
	return int(net.STEAM_ID) if net != null else 0


func _write_member(text):
	var lobby = _lobby()
	if lobby > 0 and steam != null:
		steam.setLobbyMemberData(lobby, KEY, text)


func _read_member(id):
	var lobby = _lobby()
	if lobby > 0 and steam != null:
		return str(steam.getLobbyMemberData(lobby, id, KEY))
	return ""


func _hud():
	var player = _my_player()
	if player == null:
		return null
	var hud = player.get("hud")
	return hud if hud != null and is_instance_valid(hud) else null


func _zone_of(player):
	var zone = player.get("current_zone")
	var owner = player.get("current_zone_owner")
	return [str(zone), int(owner) if owner != null else -1]


# --- what a player says ---

func encode(show, number):
	var p = show["pos"]
	return "1;%.2f;%.2f;%.2f;%.3f;%.1f;%s;%d;%s;%s;%.1f;%d;%s" % [p.x, p.y, p.z, show["yaw"], show["width"],
		show["zone"], show["zone_owner"], show["video"], show["state"], show["at"], number, clean_title(show.get("title", ""))]


# a film title as shown in the Screens list: one line, no separators or markup, 60 characters at most
static func clean_title(text):
	var out = ""
	for c in str(text):
		if c.ord_at(0) >= 32 and not c in [";", "[", "]", "\\"]:
			out += c
	return out.strip_edges().left(60)


# everything here comes from another player: check it all
static func decode(text):
	if text.length() > 300:
		return null
	var f = text.split(";")
	if (f.size() != 12 and f.size() != 13) or f[0] != "1":
		return null
	for i in [1, 2, 3, 4, 5, 10]:
		if not f[i].is_valid_float():
			return null
		var v = float(f[i])
		if is_nan(v) or is_inf(v) or abs(v) > 100000.0:
			return null
	if not f[7].is_valid_integer() or not f[11].is_valid_integer():
		return null
	var zone = RegEx.new()
	zone.compile("^[a-z0-9_]{1,40}$")
	if zone.search(f[6]) == null:
		return null
	if f[8] != "" and Tools.video_id(f[8]) != f[8]:
		return null
	if not f[9] in ["n", "l", "p", "s"]:
		return null
	return {"pos": Vector3(float(f[1]), float(f[2]), float(f[3])), "yaw": float(f[4]),
		"width": clamp(float(f[5]), MIN_WIDTH, MAX_WIDTH), "zone": f[6], "zone_owner": int(f[7]),
		"video": f[8], "state": f[9] if f[8] != "" else "n",
		"at": clamp(float(f[10]), 0.0, MAX_SECONDS), "seq": int(f[11]),
		"title": clean_title(f[12]) if f.size() == 13 and f[8] != "" else ""}


# where the film should be by now
func expected(show):
	if show["state"] == "p":
		return show["at"] + max(0.0, clock - show["seen"])
	return show["at"]


func my_position():
	if mine == null:
		return 0.0
	if watching == _my_id() and session != null and session.state == "playing":
		return session.position()
	if mine["state"] == "p":
		return mine["at"] + clock - mine["since"]
	return mine["at"]


func _say():
	next_write = clock + REPEAT
	dirty = false
	if mine == null:
		_write_member("")
		return
	seq += 1
	var out = mine.duplicate()
	out["at"] = my_position()
	_write_member(encode(out, seq))


func _set_state(state, at):
	mine["state"] = state
	mine["at"] = at
	mine["since"] = clock
	dirty = true
	_refresh_shows()


func _refresh_shows():
	var me = _my_id()
	var seen = {}
	if mine != null:
		var own = mine.duplicate()
		own["at"] = my_position()
		own["seen"] = clock
		own["seq"] = seq
		seen[me] = own
	if _lobby() > 0:
		for player in get_tree().get_nodes_in_group("player"):
			if not is_instance_valid(player) or player.get("owner_id") == null or player.is_in_group("controlled_player"):
				continue
			var id = int(player.get("owner_id"))
			if id <= 0 or id == me or seen.size() >= 24:
				continue
			var data = decode(_read_member(id))
			if data == null:
				continue
			var old = shows.get(id)
			data["seen"] = old["seen"] if old != null and old["seq"] == data["seq"] else clock
			seen[id] = data
	shows = seen


# --- screens and playback ---

func _sync_screens():
	var player = _my_player()
	var here = _zone_of(player) if player != null else null
	for id in screens.keys():
		var s = shows.get(id)
		var node = screens[id]
		if not is_instance_valid(node) or s == null or here == null or s["zone"] != here[0] or s["zone_owner"] != here[1] \
				or node.global_transform.origin.distance_to(s["pos"]) > 0.05 or abs(node.width - s["width"]) > 0.05 \
				or abs(node.rotation.y - wrapf(s["yaw"], -PI, PI)) > 0.01:
			if is_instance_valid(node):
				node.queue_free()
			screens.erase(id)
		elif id != _my_id() and id != tuned:
			node.queue_free()
			screens.erase(id)
			if id == watching:
				_stop_session()
	if here == null:
		return
	for id in shows:
		var s = shows[id]
		if screens.has(id) or s["zone"] != here[0] or s["zone_owner"] != here[1]:
			continue
		# other players' screens only appear for whoever tunes in to them, so none can block another
		if id != _my_id() and id != tuned:
			continue
		var node = Screen.new()
		node.build(s["width"])
		player.get_parent().add_child(node)
		node.global_transform = Transform(Basis(Vector3.UP, s["yaw"]), s["pos"])
		screens[id] = node


# the screen I tuned in to, if it has a film on
func _pick():
	if _my_player() == null or tuned == 0:
		return 0
	if not shows.has(tuned):
		tuned = 0
		list_ids = []
		_toast("The screen you were watching was taken down.", 4.0)
		return 0
	if not screens.has(tuned):
		return 0
	return tuned if shows[tuned]["state"] != "n" else 0


func _stop_session():
	if session != null:
		session.close()
		retired.append(session)
		session = null
	if audio != null and is_instance_valid(audio):
		audio.stop()
		audio.queue_free()
	audio = null
	if screens.has(watching) and is_instance_valid(screens[watching]) and (not shows.has(watching) or shows[watching]["state"] != "s"):
		screens[watching].show_texture(null)
	watching = 0


func _start_session(id, at):
	_stop_session()
	watching = id
	session_video = shows[id]["video"]
	session = Stream.new()
	session_started_for = at
	session.open(session_video, at, tools.ffmpeg(), tools)


func _begin():
	var screen = screens[watching]
	# like a drive-in's car radio: the same sound from every side and at any distance
	var player = AudioStreamPlayer.new()
	var generator = AudioStreamGenerator.new()
	generator.mix_rate = Stream.RATE
	generator.buffer_length = 0.4
	player.stream = generator
	# on the film's channel before it enters the tree, or "Mute other sounds" would take it for another sound
	player.bus = _film_bus()
	audio = player
	add_child(player)
	_set_volume(player)
	player.play()
	session.start(player.get_stream_playback())


func _drive(delta):
	for s in retired.duplicate():
		if s.finished():
			s.join()
			retired.erase(s)
	var id = _pick()
	# the owner is not watching (walked off, films hidden): nothing to wait for, let the others start
	if mine != null and mine["state"] == "l" and (id != _my_id() or not tools.installed()):
		_set_state("p", mine["at"])
	if id != watching and session != null:
		_stop_session()
	if id == 0 or not tools.installed():
		return
	var show = shows[id]
	var screen = screens[id]
	var mine_now = id == _my_id()

	if show["state"] == "s":
		if session != null:
			# keep the still picture up
			screen.show_texture(session.texture)
			session.close()
			retired.append(session)
			session = null
			if audio != null and is_instance_valid(audio):
				audio.queue_free()
			audio = null
		watching = id
		return

	var retry_key = "%d:%s" % [id, show["video"]]
	var at = expected(show)
	if session != null and (watching != id or session_video != show["video"]):
		_stop_session()
	if session == null:
		if failed.get(retry_key, 0.0) > clock:
			return
		_start_session(id, at + (LEAD if show["state"] == "p" else 0.0))
		return

	match session.state:
		"error":
			_toast("Movie Theatre: " + session.error, 8.0)
			failed[retry_key] = clock + 30.0
			if not ytdlp_rechecked and not tools.downloading():
				# YouTube may have changed: get the newest yt-dlp before the retry
				ytdlp_rechecked = true
				tools.download(true)
			_stop_session()
			if mine_now:
				_set_state("n", 0.0)
			return
		"ready":
			screen.show_texture(session.texture)
			if mine_now:
				mine["title"] = clean_title(session.title)
			if mine_now and show["state"] == "l":
				_begin()
				_set_state("p", session.start_at)
			elif show["state"] == "p":
				if at >= session.start_at:
					var late = at - session.start_at
					if late > 1.0 and session.skip(late) < late - DRIFT:
						_start_session(id, at + LEAD)
						return
					_begin()
				elif session.start_at - at > LEAD + DRIFT:
					_stop_session()
		"playing":
			session.update(delta)
			screen.show_texture(session.texture)
			if not mine_now and show["state"] == "p" and abs(session.position() - at) > DRIFT:
				_start_session(id, at + LEAD)
			elif not mine_now and show["state"] == "p" and at - session.position() > 0.8:
				session.skip(at - session.position())       # a little behind: hop forward
			elif not mine_now and show["state"] == "l":
				_stop_session()
		"ended":
			if mine_now:
				_stop_session()
				mine["video"] = ""
				_set_state("n", 0.0)
	if session != null and session.state == "ready":
		session.update(delta)


# --- the owner's buttons ---

func play_link(text):
	if mine == null:
		return
	var id = Tools.video_id(text)
	if id == "":
		_toast("That doesn't look like a YouTube link.", 4.0)
		return
	if not tools.installed():
		_toast("Still getting the video helpers ready (one time, about 250 MB). Try again in a minute.", 5.0)
		return
	failed.clear()
	_stop_session()
	tuned = _my_id()           # playing a film tunes you in to your own screen
	list_ids = []
	mine["video"] = id
	mine["title"] = ""
	_set_state("l", 0.0)


func pause_or_resume():
	if mine == null or mine["video"] == "":
		return
	if mine["state"] == "s":
		_set_state("l", mine["at"])
	elif mine["state"] == "p":
		_set_state("s", my_position())


func stop_film():
	if mine == null:
		return
	mine["video"] = ""
	_set_state("n", 0.0)
	_stop_session()
	if screens.has(_my_id()):
		screens[_my_id()].show_texture(null)


func seek(by):
	if mine == null or mine["video"] == "":
		return
	var at = max(0.0, my_position() + by)
	var paused = mine["state"] == "s"
	_stop_session()
	failed.clear()
	_set_state("s" if paused else "l", at)


func remove_screen():
	_stop_session()
	mine = null
	_refresh_shows()
	_sync_screens()
	_say()


# --- placing ---

func start_placing():
	var player = _my_player()
	if player == null or ghost != null:
		return
	_close_menu()
	if mine != null:
		place_width = mine["width"]
	ghost = Screen.new()
	ghost.build(place_width, true)
	player.get_parent().add_child(ghost)
	place_turn = 0.0
	grab_at = null
	_lock()
	_move_ghost()
	_toast("Move the mouse to move the screen    Left/Right or mouse wheel: turn    +/-: size\nClick or Enter: place    Right click or Esc: cancel", 86400.0)


# the point of the ground or water under the mouse (camera ray), or null
func _mouse_ground():
	var player = _my_player()
	var view = player.get_viewport() if player != null else null
	var camera = view.get_camera() if view != null else null
	if camera == null or player.get_world() == null:
		return null
	var at = get_viewport().get_mouse_position()
	var holder = view.get_parent()
	if holder is ViewportContainer and view.size.x > 0 and view.size.y > 0:
		var box = holder.get_global_rect()
		at = (at - box.position) * (view.size / box.size)
	var from = camera.project_ray_origin(at)
	var to = from + camera.project_ray_normal(at) * 300.0
	var hit = player.get_world().direct_space_state.intersect_ray(from, to, [player], 1 | 256)
	return null if hit.empty() else hit["position"]


func _surface(at, feet):
	var player = _my_player()
	var space = player.get_world().direct_space_state
	# 1 is the ground, 256 the top of the water
	var hit = space.intersect_ray(Vector3(at.x, feet + 12.0, at.z), Vector3(at.x, feet - 30.0, at.z), [player], 1 | 256)
	return hit["position"].y if not hit.empty() else feet


func placement():
	var player = _my_player()
	var me = player.global_transform.origin
	var at
	if grab_at != null:
		at = grab_at
	else:
		# no ground under the mouse yet: straight ahead
		var forward = -player.global_transform.basis.z
		forward.y = 0
		at = me + forward.normalized() * place_distance
		at.y = _surface(at, me.y)
	# the front (+Z) looks back at whoever is placing it, then turned by hand
	var back = me - at
	back.y = 0
	var face = atan2(back.x, back.z) if back.length() > 0.1 else player.global_transform.basis.get_euler().y
	return {"pos": at, "yaw": wrapf(face + place_turn, -PI, PI)}


func _move_ghost():
	var p = placement()
	ghost.global_transform = Transform(Basis(Vector3.UP, p["yaw"]), p["pos"])


func confirm_placing():
	var player = _my_player()
	if ghost == null or player == null:
		return
	var p = placement()
	var zone = _zone_of(player)
	var old = mine
	_stop_session()
	mine = {"pos": p["pos"], "yaw": p["yaw"], "width": place_width, "zone": zone[0], "zone_owner": zone[1],
		"video": "", "state": "n", "at": 0.0, "since": clock, "title": ""}
	if old != null:
		# moving the screen keeps the film
		mine["video"] = old["video"]
		mine["title"] = old.get("title", "")
		if old["video"] != "":
			var at = old["at"] + (clock - old["since"] if old["state"] == "p" else 0.0)
			mine["state"] = "s"
			mine["at"] = at
	cancel_placing()
	_refresh_shows()
	_sync_screens()
	_say()
	_toast("Screen placed. Press M for the controls.", 5.0)


func cancel_placing():
	if ghost != null:
		ghost.queue_free()
		ghost = null
		toast.visible = false
	_unlock()


func _input(event):
	if btn_pressed:
		if event is InputEventMouseMotion:
			if not btn_dragging and event.position.distance_to(press_pos) > 4.0:
				btn_dragging = true
			if btn_dragging:
				var area = get_viewport().get_visible_rect().size
				var pos = event.position + drag_offset
				pos.x = clamp(pos.x, 0, max(0, area.x - button.rect_size.x))
				pos.y = clamp(pos.y, 0, max(0, area.y - button.rect_size.y))
				button.rect_position = pos
		elif event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
			btn_pressed = false
			if btn_dragging:
				btn_dragging = false
				button_spot = button.rect_position
				_save_config()
			else:
				_toggle_menu()
		return
	if ghost != null and event is InputEventMouseButton and event.pressed:
		match event.button_index:
			BUTTON_LEFT:
				confirm_placing()
			BUTTON_RIGHT:
				cancel_placing()
			BUTTON_WHEEL_UP:
				place_turn += deg2rad(5.0)
			BUTTON_WHEEL_DOWN:
				place_turn -= deg2rad(5.0)
		get_tree().set_input_as_handled()
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	if ghost != null:
		var handled = true
		match event.scancode:
			KEY_LEFT:
				place_turn += deg2rad(5.0)
			KEY_RIGHT:
				place_turn -= deg2rad(5.0)
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT:
				var step = -1.0 if event.scancode in [KEY_MINUS, KEY_KP_SUBTRACT] else 1.0
				place_width = clamp(place_width + step, MIN_WIDTH, MAX_WIDTH)
				var parent = ghost.get_parent()
				ghost.queue_free()
				ghost = Screen.new()
				ghost.build(place_width, true)
				parent.add_child(ghost)
			KEY_ENTER, KEY_KP_ENTER:
				if not event.echo:
					confirm_placing()
			KEY_ESCAPE:
				cancel_placing()
			_:
				handled = false
		if handled:
			get_tree().set_input_as_handled()
	elif menu.visible and event.scancode == KEY_ESCAPE:
		_close_menu()
		get_tree().set_input_as_handled()
	elif event.scancode == MENU_KEY and not event.echo:
		if menu.visible:
			if not link.has_focus():
				_close_menu()
				get_tree().set_input_as_handled()
		elif _hud_free():
			_open_menu()
			get_tree().set_input_as_handled()


# --- every frame ---

func _process(delta):
	clock += delta
	_tick_tools()
	var player = _my_player()
	button.visible = _button_shown()
	if not button.visible:
		btn_pressed = false
		btn_dragging = false
		if menu.visible and _hud() != null and _hud().get("popups") is Array and _hud().get("popups").size() > 1:
			_close_menu()          # another window opened over our menu
	if player == null:
		# left the server: nothing of it carries over
		_set_muted(false)
		if mine != null or not shows.empty() or session != null:
			_stop_session()
			mine = null
			shows = {}
			screens = {}
			cancel_placing()
			_close_menu()
		return
	_apply_theme()
	if ghost != null:
		var under = _mouse_ground()
		if under != null:
			grab_at = under
		_move_ghost()
	if clock >= next_read:
		next_read = clock + 0.5
		_refresh_shows()
		_sync_screens()
		var n = count_playing()
		if n != playing_count:
			playing_count = n
			button.update()
	if mine != null and (dirty or clock >= next_write):
		_say()
	_drive(delta)
	_set_muted(mute_others and watching != 0)
	if toast.visible and clock > toast_until:
		toast.visible = false
	if menu.visible:
		_update_menu()


# the helpers download and update by themselves, in the background, from the start of the game
func _tick_tools():
	if clock < next_tools_try or tools.downloading():
		return
	if not tools.installed():
		tools.download()
		next_tools_try = clock + 120.0
	elif tools.needs_check():
		tools.download()
		next_tools_try = clock + 1800.0
	else:
		next_tools_try = clock + 600.0


# --- the screen furniture ---

# like Plushie's button: hidden while the HUD is hidden or any game window (inventory, shop, menus,
# options, another mod's popup) is open; our own menu and placing don't hide it
func _button_shown():
	var hud = _hud()
	if _my_player() == null or hud == null:
		return false
	if hud.get("menu") != 0 or hud.get("hud_hidden") == true:
		return false
	var popups = hud.get("popups")
	if typeof(popups) == TYPE_ARRAY:
		for entry in popups:
			if entry != POPUP_ID:
				return false
	var options = get_node_or_null("/root/OptionsMenu")
	if options != null and options.get("open") == true:
		return false
	return true


func _hud_free():
	var hud = _hud()
	if hud == null or hud.get("menu") != 0 or hud.get("hud_hidden") == true or hud.get("using_chat") == true:
		return false
	var popups = hud.get("popups")
	return typeof(popups) != TYPE_ARRAY or popups.empty()


func _lock():
	var hud = _hud()
	if hud == null:
		return
	var popups = hud.get("popups")
	if typeof(popups) == TYPE_ARRAY and not popups.has(POPUP_ID):
		popups.append(POPUP_ID)
	locked_hud = hud


func _unlock():
	if locked_hud != null and is_instance_valid(locked_hud):
		var popups = locked_hud.get("popups")
		if typeof(popups) == TYPE_ARRAY:
			popups.erase(POPUP_ID)
	locked_hud = null


func _open_menu():
	menu.visible = true
	button.update()
	_lock()
	_update_menu()


func _close_menu():
	if menu != null and menu.visible:
		menu.visible = false
		button.update()
		link.release_focus()
		_save_config()
		_unlock()


func _on_button_input(event):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed:
		btn_pressed = true
		btn_dragging = false
		press_pos = event.global_position
		drag_offset = button.rect_position - press_pos
		button.accept_event()


func _on_button_hover(inside):
	btn_hover = inside
	button.update()


func _glass(fill, edge, radius, shadow):
	var box = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = shadow
	return box


# a clapperboard with its top stick lifted a little
func _draw_button():
	var box = button.rect_size
	var fill = Color(0.3, 1.0, 1.0, 0.30 if btn_hover else 0.16)
	if menu.visible:
		fill = Color(0.3, 1.0, 1.0, 0.45)
	button.draw_style_box(_glass(fill, Color(0.55, 1.0, 1.0, 0.8 if btn_hover else 0.5), 8, 0), Rect2(Vector2(), box))
	var white = Color(1, 1, 1, 0.95)
	var dark = Color(0.06, 0.12, 0.18, 0.95)
	# the slate
	button.draw_rect(Rect2(8, 15, 19, 13), white)
	button.draw_rect(Rect2(8, 15, 19, 4), dark)
	for i in range(3):
		var x = 10.0 + i * 6.0
		button.draw_colored_polygon(PoolVector2Array([Vector2(x, 15), Vector2(x + 3, 15), Vector2(x + 1.5, 19), Vector2(x - 1.5, 19)]), white)
	button.draw_line(Vector2(10, 23), Vector2(25, 23), Color(0.06, 0.12, 0.18, 0.5), 1.0)
	# the stick, hinged at the slate's top left corner and opened about 20 degrees
	var hinge = Vector2(8, 14)
	var turn = deg2rad(-20.0)
	var stick = []
	for p in [Vector2(0, 0), Vector2(19, 0), Vector2(19, -4), Vector2(0, -4)]:
		stick.append(hinge + p.rotated(turn))
	button.draw_colored_polygon(PoolVector2Array(stick), dark)
	for i in range(3):
		var x = 2.0 + i * 6.0
		var stripe = []
		for p in [Vector2(x, 0), Vector2(x + 3, 0), Vector2(x + 4.5, -4), Vector2(x + 1.5, -4)]:
			stripe.append(hinge + p.rotated(turn))
		button.draw_colored_polygon(PoolVector2Array(stripe), white)
	button.draw_circle(hinge + Vector2(0.5, -0.5), 1.4, white)
	# how many screens are playing right now, in a small circle over the middle of the icon
	if playing_count > 0:
		var at = box / 2.0        # in the middle, so it stays on screen wherever the button is dragged
		button.draw_circle(at, 10.0, Color(0.0, 1.0, 1.0, 1.0))
		button.draw_circle(at, 8.6, Color(0.04, 0.1, 0.16, 1.0))
		var text = str(playing_count) if playing_count < 10 else "9+"
		var font = _badge_font(text.length())
		var size = font.get_string_size(text)
		button.draw_string(font, at + Vector2(-size.x / 2.0, font.get_ascent() - size.y / 2.0), text, Color(1, 1, 1))


# Godot's own built-in font: crisp at this size, unlike the game's fonts
func _badge_font(_chars):
	if badge_font == null:
		var probe = Control.new()
		badge_font = probe.get_font("font")
		probe.free()
	return badge_font


func count_playing():
	var player = _my_player()
	if player == null:
		return 0
	var here = _zone_of(player)
	var n = 0
	for id in shows:
		var s = shows[id]
		if s["state"] == "p" and s["zone"] == here[0] and s["zone_owner"] == here[1]:
			n += 1
	return n


func _add_tooltip(control, header, body):
	var path = "res://Scenes/Singletons/Tooltips/tooltip_node.tscn"
	var scene = load(path) if ResourceLoader.exists(path) else null
	if scene == null or get_node_or_null("/root/Tooltip") == null:
		control.hint_tooltip = header
		return
	var tip = scene.instance()
	tip.header = "[color=#6a4420]" + header + "[/color]"
	tip.body = body
	tip.mouse_filter = Control.MOUSE_FILTER_PASS
	control.add_child(tip)


func _toggle_menu():
	if menu.visible:
		_close_menu()
	elif _hud_free():
		_open_menu()


func _toast(text, seconds):
	toast.text = text
	toast.visible = true
	toast_until = clock + seconds


func _apply_theme():
	if themed:
		return
	var hud = _hud()
	var main = hud.get_node_or_null("main") if hud != null else null
	if main != null and main.theme != null:
		themed = true
		for c in [menu, toast]:
			c.theme = main.theme


func _button(parent, text, method, arguments = []):
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.connect("pressed", self, method, arguments)
	parent.add_child(b)
	return b


func _row(parent, name):
	var row = HBoxContainer.new()
	row.add_constant_override("separation", 8)
	parent.add_child(row)
	rows[name] = row
	return row


func _build_ui():
	layer = CanvasLayer.new()
	layer.layer = 8
	add_child(layer)

	# the same 34 px glass button as the other mods (Plushie's look), with a clapperboard on it
	button = Control.new()
	button.rect_size = Vector2(34, 34)
	button.rect_min_size = Vector2(34, 34)
	button.rect_position = button_spot
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.visible = false
	button.connect("draw", self, "_draw_button")
	button.connect("gui_input", self, "_on_button_input")
	button.connect("mouse_entered", self, "_on_button_hover", [true])
	button.connect("mouse_exited", self, "_on_button_hover", [false])
	layer.add_child(button)
	_add_tooltip(button, "Movie Theatre", "Click (or press M) to place a screen and play films. Drag to move this button")

	menu = PanelContainer.new()
	menu.visible = false
	menu.anchor_left = 0.5
	menu.anchor_right = 0.5
	menu.anchor_top = 0.18
	menu.anchor_bottom = 0.18
	menu.margin_left = -320
	menu.margin_right = 320
	layer.add_child(menu)
	var pad = MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		pad.add_constant_override(side, 18)
	menu.add_child(pad)
	var box = VBoxContainer.new()
	box.add_constant_override("separation", 10)
	pad.add_child(box)

	var head = Label.new()
	head.text = "Movie Theatre"
	head.align = Label.ALIGN_CENTER
	box.add_child(head)
	status = Label.new()
	status.autowrap = true
	status.align = Label.ALIGN_CENTER
	status.rect_min_size = Vector2(560, 0)
	box.add_child(status)


	var place = _row(box, "place")
	rows["place_button"] = _button(place, "Place a screen", "start_placing")
	rows["remove_button"] = _button(place, "Remove my screen", "remove_screen")

	var film = _row(box, "link")
	link = LineEdit.new()
	link.placeholder_text = "Paste a YouTube link"
	link.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link.max_length = 200
	link.connect("text_entered", self, "play_link")
	film.add_child(link)
	var go = _button(film, "Play", "_on_play")
	go.size_flags_horizontal = 0

	var controls = _row(box, "controls")
	_button(controls, "-30 s", "seek", [-30.0])
	rows["pause_button"] = _button(controls, "Pause", "pause_or_resume")
	_button(controls, "+30 s", "seek", [30.0])
	_button(controls, "Stop", "stop_film")

	# where the film is, and for the owner a way to jump anywhere in it
	var timeline = _row(box, "time")
	time_slider = HSlider.new()
	time_slider.step = 0.0
	time_slider.scrollable = false
	time_slider.focus_mode = Control.FOCUS_NONE
	time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_slider.connect("drag_started", self, "_on_time_drag_started")
	time_slider.connect("drag_ended", self, "_on_time_drag_ended")
	timeline.add_child(time_slider)
	time_label = Label.new()
	time_label.rect_min_size = Vector2(120, 0)
	time_label.align = Label.ALIGN_RIGHT
	timeline.add_child(time_label)

	var sound = _row(box, "sound")
	var label = Label.new()
	label.text = "Volume"
	sound.add_child(label)
	volume_slider = HSlider.new()
	volume_slider.max_value = 2.0
	volume_slider.step = 0.05
	volume_slider.value = volume
	volume_slider.focus_mode = Control.FOCUS_NONE
	volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	volume_slider.connect("value_changed", self, "_on_volume")
	sound.add_child(volume_slider)
	volume_label = Label.new()
	volume_label.rect_min_size = Vector2(52, 0)
	volume_label.align = Label.ALIGN_RIGHT
	volume_label.text = "%d%%" % int(round(volume * 100))
	sound.add_child(volume_label)
	mute_box = CheckBox.new()
	mute_box.text = "Mute other sounds"
	mute_box.pressed = mute_others
	mute_box.focus_mode = Control.FOCUS_NONE
	mute_box.connect("toggled", self, "_on_mute")
	sound.add_child(mute_box)

	# every screen that is out, to tune in to like a drive-in radio
	var heading = Label.new()
	heading.text = "Screens"
	heading.align = Label.ALIGN_CENTER
	box.add_child(heading)
	rows["screens_heading"] = heading
	screen_list = VBoxContainer.new()
	screen_list.add_constant_override("separation", 6)
	box.add_child(screen_list)

	var bottom = _row(box, "bottom")
	_button(bottom, "Done", "_close_menu")

	toast = Label.new()
	toast.visible = false
	toast.align = Label.ALIGN_CENTER
	toast.autowrap = true
	toast.anchor_left = 0.2
	toast.anchor_right = 0.8
	toast.anchor_top = 0.1
	toast.anchor_bottom = 0.1
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(toast)


func _update_menu():
	var ready = tools.installed()
	var has = mine != null
	var text
	if not tools.installed() and tools.downloading():
		text = "Getting the video helpers ready (one time, about 250 MB): " + tools.progress
	elif not tools.installed() and tools.error != "":
		text = tools.error
	elif not tools.installed():
		text = "Getting the video helpers ready..."
	elif session != null and session.state == "loading":
		text = "Loading the film: %s..." % session.phase
	elif session != null and session.title != "":
		text = session.title.left(80)
	elif has:
		text = "Your screen is up. Paste a link."
	elif not shows.empty():
		text = "Only the player who placed a screen controls it."
	else:
		text = "Place a screen to start your own show."
	status.text = text
	rows["place_button"].text = "Move my screen" if has else "Place a screen"
	rows["remove_button"].visible = has
	rows["link"].visible = has
	rows["controls"].visible = has and ready and mine["video"] != ""
	_update_time_row()
	if has:
		rows["pause_button"].text = "Resume" if mine["state"] == "s" else "Pause"
	_update_screen_list()
	menu.rect_size = Vector2(menu.rect_size.x, 0)


func _name_of(id):
	if id == _my_id():
		return "You"
	var net = _network()
	var name = ""
	if net != null and net.has_method("_get_username_from_id"):
		name = str(net._get_username_from_id(id))
	if (name == "" or name == "null") and steam != null:
		name = str(steam.getFriendPersonaName(id))
	name = clean_title(name).left(20)
	return name if name != "" and name != "null" else "Someone"


func _screen_line(id):
	var s = shows[id]
	var what = "nothing on"
	if s["state"] == "p" or s["state"] == "l":
		what = s["title"] if s["title"] != "" else "a film"
	elif s["state"] == "s":
		what = "paused" + (": " + s["title"] if s["title"] != "" else "")
	var player = _my_player()
	var far = ""
	if player != null:
		far = "  (%d m)" % int(player.global_transform.origin.distance_to(s["pos"]))
	if what.length() > 22:
		what = what.left(21).strip_edges() + "..."
	return "%s: %s%s" % [_name_of(id), what, far]


# the Screens list: every screen up in this zone; Tune in, or Close on the one I watch
func _update_screen_list():
	var ids = []
	var player = _my_player()
	var here = _zone_of(player) if player != null else null
	for id in shows:
		if here != null and shows[id]["zone"] == here[0] and shows[id]["zone_owner"] == here[1]:
			ids.append(id)
	ids.sort()
	var want = [tuned] + ids
	if want != list_ids:
		list_ids = want
		for child in screen_list.get_children():
			screen_list.remove_child(child)
			child.queue_free()
		for id in ids:
			_add_screen_row(id)
	for row in screen_list.get_children():
		var id = row.get_meta("screen")
		if shows.has(id):
			row.get_child(0).text = _screen_line(id)
	var any = not ids.empty()
	rows["screens_heading"].visible = any
	screen_list.visible = any


func _add_screen_row(id):
	var row = HBoxContainer.new()
	row.set_meta("screen", id)
	row.add_constant_override("separation", 8)
	var label = Label.new()
	label.text = _screen_line(id)
	label.clip_text = true
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var b = Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.rect_min_size = Vector2(120, 0)
	b.text = "Close" if tuned == id else "Tune in"
	b.connect("pressed", self, "tune", [0 if tuned == id else id])
	row.add_child(b)
	screen_list.add_child(row)


func _on_play():
	play_link(link.text)


static func clock_text(seconds):
	var t = int(max(0.0, seconds))
	if t >= 3600:
		return "%d:%02d:%02d" % [t / 3600, (t / 60) % 60, t % 60]
	return "%d:%02d" % [t / 60, t % 60]


# the screen whose time the slider shows: the one I watch, else my own
func _time_screen():
	if tuned != 0 and shows.has(tuned) and shows[tuned]["video"] != "":
		return tuned
	if mine != null and mine["video"] != "":
		return _my_id()
	return 0


func _time_position(id):
	if id == _my_id():
		return my_position()
	if session != null and watching == id and session.state == "playing":
		return session.position()
	return expected(shows[id])


func _update_time_row():
	if session != null and session.duration > 0:
		durations[session_video] = session.duration
	var id = _time_screen()
	rows["time"].visible = id != 0 and tools.installed()
	if id == 0:
		return
	var length = durations.get(shows[id]["video"] if shows.has(id) else mine["video"], 0.0)
	var at = _time_position(id)
	time_slider.editable = id == _my_id() and length > 0
	time_slider.max_value = max(length, 1.0)
	if not time_dragging:
		time_slider.value = clamp(at, 0.0, time_slider.max_value)
	var shown = time_slider.value if time_dragging else at
	time_label.text = "%s / %s" % [clock_text(shown), clock_text(length) if length > 0 else "--:--"]


func _on_time_drag_started():
	time_dragging = true


# a click on the bar counts too: it starts and ends a drag
func _on_time_drag_ended(_changed):
	time_dragging = false
	if _time_screen() == _my_id() and time_slider.editable and abs(time_slider.value - my_position()) > 1.0:
		seek(time_slider.value - my_position())


func _on_volume(value):
	volume = value
	volume_label.text = "%d%%" % int(round(volume * 100))
	if audio != null and is_instance_valid(audio):
		_set_volume(audio)


func _set_volume(player):
	if player is AudioStreamPlayer3D:
		player.unit_db = linear2db(volume) if volume > 0.001 else -80.0
	else:
		player.volume_db = linear2db(volume) if volume > 0.001 else -80.0


func tune(id):
	if id == tuned:
		return
	tuned = id
	_stop_session()
	list_ids = []
	_sync_screens()


# the film has its own channel straight to Master: the game's main volume still applies, its sound
# effects and music volumes don't, and muting the other channels leaves only the film
func _film_bus():
	var at = AudioServer.get_bus_index(BUS)
	if at < 0:
		AudioServer.add_bus()
		at = AudioServer.bus_count - 1
		AudioServer.set_bus_name(at, BUS)
		AudioServer.set_bus_send(at, "Master")
	return BUS


# while watching a film with "Mute other sounds" on: every other sound is silenced. Some sounds (speech,
# the campfire) play straight to Master, which can't be muted without the film, so each sound player
# (now or later) is moved to a muted channel of its own and given back its channel afterwards. The other
# channels that reach Master are muted too, for sounds from elsewhere.
func _set_muted(on):
	if on and muted.empty() and quieted.empty():
		for i in range(1, AudioServer.bus_count):
			var name = AudioServer.get_bus_name(i)
			if name != BUS and name != QUIET and AudioServer.get_bus_send(i) == "Master" and not AudioServer.is_bus_mute(i):
				AudioServer.set_bus_mute(i, true)
				muted.append(name)
		_quiet_bus()
		quiet_stack = [get_tree().root]
		if not get_tree().is_connected("node_added", self, "_quiet"):
			get_tree().connect("node_added", self, "_quiet")
		next_quiet_scan = clock + 0.5
		_quiet_some()
	elif on:
		if not quiet_stack.empty():
			_quiet_some()
		# a script may set a silenced sound's channel again (often in its _ready): only those are checked, a
		# few per frame, never the whole game (a full walk of ~14,000 nodes took ~60 ms and stuttered every
		# 2 s in 1.7.1)
		if check_keys.empty() and clock >= next_quiet_scan:
			next_quiet_scan = clock + 0.5
			check_keys = quieted.keys()
		var checked = 0
		while not check_keys.empty() and checked < 120:
			checked += 1
			var key = check_keys.pop_back()
			if not quieted.has(key):
				continue
			var node = quieted[key][0].get_ref()
			if node == null:
				quieted.erase(key)
			elif node.bus != QUIET:
				quieted[key][1] = node.bus
				node.bus = QUIET
	elif not on and (not muted.empty() or not quieted.empty() or not quiet_stack.empty()):
		quiet_stack = []
		check_keys = []
		if get_tree().is_connected("node_added", self, "_quiet"):
			get_tree().disconnect("node_added", self, "_quiet")
		for name in muted:
			var i = AudioServer.get_bus_index(name)
			if i >= 0:
				AudioServer.set_bus_mute(i, false)
		muted = []
		for key in quieted:
			var node = quieted[key][0].get_ref()
			if node != null and node.bus == QUIET:
				node.bus = quieted[key][1]
		quieted = {}


func _quiet_bus():
	var at = AudioServer.get_bus_index(QUIET)
	if at < 0:
		AudioServer.add_bus()
		at = AudioServer.bus_count - 1
		AudioServer.set_bus_name(at, QUIET)
		AudioServer.set_bus_send(at, "Master")
	AudioServer.set_bus_mute(at, true)


# part of the first scan, within a small time budget per frame
func _quiet_some():
	var start = OS.get_ticks_usec()
	while not quiet_stack.empty() and OS.get_ticks_usec() - start < SCAN_BUDGET_USEC:
		var node = quiet_stack.pop_back()
		if not is_instance_valid(node):
			continue
		_quiet(node)
		for child in node.get_children():
			quiet_stack.append(child)


func _quiet_all():
	quiet_stack = [get_tree().root]
	while not quiet_stack.empty():
		_quiet_some()


func _quiet(node):
	if not (node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D):
		return
	if node == audio or node.bus == BUS or node.bus == QUIET:
		return
	quieted[node.get_instance_id()] = [weakref(node), node.bus]
	node.bus = QUIET


func _on_mute(on):
	mute_others = on
	_save_config()


func _load_config():
	var f = File.new()
	if f.open(CONFIG_PATH, File.READ) != OK:
		return
	var data = JSON.parse(f.get_as_text()).result
	f.close()
	if typeof(data) == TYPE_DICTIONARY:
		volume = clamp(float(data.get("level", volume)), 0.0, 2.0)
		mute_others = data.get("mute_others", false) == true
		if data.has("x") and data.has("y"):
			button_spot = Vector2(clamp(float(data["x"]), 0, 1880), clamp(float(data["y"]), 0, 1040))


func _save_config():
	var f = File.new()
	if f.open(CONFIG_PATH, File.WRITE) == OK:
		f.store_string(JSON.print({"level": volume, "mute_others": mute_others, "x": button_spot.x, "y": button_spot.y}))
		f.close()
