## Writes Godot's own licence and its third-party notices, which must ship with the
## exported game (the engine is inside IronLine.exe and IronLineLauncher.exe):
##   godot --headless --script tools/godot_licenses.gd -- <out dir>
extends SceneTree


func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var f := FileAccess.open(out.path_join("GODOT_LICENSE.txt"), FileAccess.WRITE)
	f.store_string("Iron Line is made with the Godot Engine %s (https://godotengine.org).\n\n" % Engine.get_version_info().string)
	f.store_string(Engine.get_license_text())
	f.close()
	var lines := PackedStringArray(["Third-party components inside the Godot Engine, and their licences.", ""])
	for part in Engine.get_copyright_info():
		lines.append("- " + String(part.name))
		for p in part.parts:
			lines.append("  files: " + ", ".join(p.files))
			lines.append("  copyright: " + "; ".join(p.copyright))
			lines.append("  licence: " + String(p.license))
	lines.append("")
	lines.append("Licence texts:")
	var info := Engine.get_license_info()
	for name in info:
		lines.append("")
		lines.append("=== " + String(name) + " ===")
		lines.append(String(info[name]))
	f = FileAccess.open(out.path_join("GODOT_THIRD_PARTY_NOTICES.txt"), FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("licences written to ", out)
	quit(0)
