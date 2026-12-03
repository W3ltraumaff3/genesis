extends SceneTree
## Renders res://icon.svg to PNGs at the sizes a Windows .ico needs.
##   godot --headless --path godot -s res://tools/release/render_icon.gd -- out=DIR
## Called by tools/release/make_icon.py, which packs the PNGs into icon.ico.

const SIZES: Array[int] = [16, 20, 24, 32, 40, 48, 64, 128, 256]
const SOURCE := "res://icon.svg"


func _initialize() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.get_slice("=", 1)
	if out.is_empty():
		printerr("render_icon: pass -- out=DIR")
		quit(2)
		return
	var svg := FileAccess.get_file_as_string(SOURCE)
	if svg.is_empty():
		printerr("render_icon: cannot read %s" % SOURCE)
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out)
	for size in SIZES:
		var img := Image.new()
		# The SVG is authored at 256 px.
		var err := img.load_svg_from_string(svg, float(size) / 256.0)
		if err != OK:
			printerr("render_icon: SVG render failed at %d px (%s)" % [size, error_string(err)])
			quit(1)
			return
		if img.get_width() != size:
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
		var path := out.path_join("icon_%d.png" % size)
		img.save_png(path)
		print("render_icon: %s" % path)
	quit(0)
