class_name ShellLinks
extends RefCounted
## External links the shell may open (docs/specs/ui.md §2.10), read from
## res://src/data/links.json:
##   kofi_item  the GENESIS pay-what-you-want shop item, https://ko-fi.com/s/<id>
##   kofi_page  the developer page for all of the developer's games, https://ko-fi.com/<handle>
## Only a strictly valid Ko-fi URL is ever returned: the shop item when set
## and valid, else the developer page; neither hides the Support items.

const PATH := "res://src/data/links.json"
## https://ko-fi.com/<handle> or https://ko-fi.com/s/<id>, nothing else.
## (\A and \z: unlike ^ and $ they never match around a newline; a page
## handle is never the bare shop prefix "s".)
const PAGE_PATTERN := "\\Ahttps://(www\\.)?ko-fi\\.com/(?!s/?\\z)[A-Za-z0-9_]{1,64}/?\\z"
const ITEM_PATTERN := "\\Ahttps://(www\\.)?ko-fi\\.com/s/[A-Za-z0-9]{1,40}/?\\z"

## Cached file contents (empty = read the file on the next call).
static var _links: Dictionary = {}


## The links file as a dictionary ({} when missing or broken).
static func load_links(path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func links() -> Dictionary:
	if _links.is_empty():
		_links = load_links()
	return _links


## Tests: use these links instead of the file (e.g. {"kofi_page": ""} hides Support).
static func use_links(d: Dictionary) -> void:
	_links = d.duplicate()
	if _links.is_empty():
		_links = {"kofi_item": "", "kofi_page": ""}


## Forgets the cache; the next call reads the file again.
static func reset_links() -> void:
	_links = {}


static func _entry(key: String) -> String:
	return str(links().get(key, "")).strip_edges()


## The Ko-fi URL the Support button opens: the GENESIS shop item when it is
## set and valid, else the developer page when valid, else "".
static func kofi_url() -> String:
	var item := _entry("kofi_item")
	if is_valid_kofi_item(item):
		return item
	var page := _entry("kofi_page")
	return page if is_valid_kofi_page(page) else ""


static func has_kofi() -> bool:
	return kofi_url() != ""


## A Ko-fi developer page or shop item URL (the only links ever opened).
static func is_valid_kofi_url(url: String) -> bool:
	return is_valid_kofi_page(url) or is_valid_kofi_item(url)


static func is_valid_kofi_page(url: String) -> bool:
	return _matches(url, PAGE_PATTERN)


static func is_valid_kofi_item(url: String) -> bool:
	return _matches(url, ITEM_PATTERN)


static func _matches(url: String, pattern: String) -> bool:
	if url == "" or url.length() > 100:
		return false
	return RegEx.create_from_string(pattern).search(url) != null


## "ko-fi.com/handle" for display.
static func display_text(url: String) -> String:
	return url.trim_prefix("https://").trim_prefix("www.").trim_suffix("/")
