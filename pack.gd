# godot --no-window -s pack.gd     (Godot 3.5) builds package/MovieTheatre/MovieTheatre.pck
extends SceneTree

const FILES = ["main.gd", "tools.gd", "stream.gd", "screen.gd"]

func _init():
	var packer = PCKPacker.new()
	packer.pck_start("package/MovieTheatre/MovieTheatre.pck", 32)
	for name in FILES:
		packer.add_file("res://mods/MovieTheatre/" + name, "source/mods/MovieTheatre/" + name)
	print("pack result: ", packer.flush(true))
	quit()
