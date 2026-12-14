# yt-dlp failing with Deno and working without it (as under Proton): fake helpers in a temporary user dir
extends SceneTree
func _init():
	var t = load("res://mods/MovieTheatre/tools.gd").new()
	var fails = 0
	var r = t.resolve("dQw4w9WgXcQ")
	print("ok" if r.get("urls", []) == ["https://x.example/v.m3u8"] and r["title"] == "Fallback film" else "FAIL", " fallback without Deno: ", r)
	if not r.has("urls"): fails += 1
	var bad = t.resolve("aaaaaaaaaaa")
	print("ok" if bad.has("error") and bad["error"].find("log") >= 0 else "FAIL", " both fail: ", bad)
	print("SUMMARY fails ", fails)
	quit()
