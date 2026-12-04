class_name BookExport
extends RefCounted
## Writes the Book of the Valley as Markdown next to the saves
## (docs/specs/ui.md §12): <dir>/<world slug>_book.md. Tests pass their own
## folder so nothing lands in the player's save folder.

const DEFAULT_DIR := "user://worlds"


static func slug(name: String) -> String:
	var out := ""
	for ch in name.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			out += ch
		elif ch == " ":
			out += "_"
	return out if not out.is_empty() else "valley"


## Path the book of `world_name` is written to.
static func path_for(world_name: String, dir: String = DEFAULT_DIR) -> String:
	return dir.path_join(slug(world_name) + "_book.md")


## Writes the book; returns the absolute path, or "" when it could not be written.
static func write(book: Dictionary, world_name: String, dir: String = DEFAULT_DIR) -> String:
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		return ""
	var path := path_for(world_name, dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(SimBook.to_markdown(book))
	f.close()
	return ProjectSettings.globalize_path(path)
