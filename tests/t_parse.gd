extends SceneTree
func _init():
	var T = load("res://mods/MovieTheatre/tools.gd")
	var r = T.parse_output('TITLE:Hi\nHEADERS:{"User-Agent": "Mozilla/5.0 X", "Accept": "*/*"}\nhttps://v\nhttps://a\n')
	print("ok" if r["ua"] == "Mozilla/5.0 X" and r["urls"] == ["https://v", "https://a"] else "FAIL", " headers read ", r)
	r = T.parse_output('TITLE:Hi\nHEADERS:{"User-Agent": "bad\\"ua"}\nhttps://v\n')
	print("ok" if r["ua"] == T.DEFAULT_UA else "FAIL", " unsafe user agent refused")
	r = T.parse_output('TITLE:Hi\nHEADERS:NA\nhttps://v\n')
	print("ok" if r["ua"] == T.DEFAULT_UA else "FAIL", " missing headers -> default")
	r = T.parse_output('TITLE:Hi\nDURATION:212.0\nhttps://v\n')
	print("ok" if r["duration"] == 212.0 else "FAIL", " length read")
	r = T.parse_output('TITLE:Live\nDURATION:NA\nhttps://v\n')
	print("ok" if r["duration"] == 0.0 else "FAIL", " no length (live) -> 0")
	quit()
