extends "res://mods/MovieTheatre/main.gd"
var lobby_data = {}       # shared between the two test clients
var me = 1
var feet = null

class FakeTools:
	extends "res://mods/MovieTheatre/tools.gd"
	func installed():
		return true
	func needs_check():
		return false
	func download(_force = false):
		pass
	func ffmpeg():
		return "/usr/local/bin/ffmpeg"
	func resolve(video):
		return {"title": "Test film " + video, "urls": ["/tmp/clip90.mp4"], "duration": 90.0}

func _ready():
	tools = FakeTools.new()
func _lobby():
	return 99
func _my_id():
	return me
func _my_player():
	return feet
func _write_member(text):
	lobby_data[me] = text
func _read_member(id):
	return lobby_data.get(id, "")
func _name_of(id):
	return "You" if id == me else "Player %d" % id
func _zone_of(player):
	if player.get("current_zone") == null:
		return ["main_zone", -1]       # render stand-ins have no zone
	return ._zone_of(player)
