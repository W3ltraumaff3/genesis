class_name ToastAvoid
extends RefCounted
## Keeps toast stacks off open windows' title bars (QA: at 720p toasts covered
## the register's title and close button). Windows and dialogs join GROUP and
## implement `toast_avoid_rect() -> Rect2` (their title bar in global canvas
## coordinates); the HUD's UiToasts and the shell's ToastStack ask top().
## No dependencies on purpose: shell and HUD scripts both use it.

const GROUP := "toast_avoid"


## Top edge for a toast column `ctl` (in its parent's coordinates):
## `default_top`, or just below the title bar of any open window in GROUP
## that the column would cover.
static func top(ctl: Control, default_top: float) -> float:
	if ctl == null or not ctl.is_inside_tree():
		return default_top
	var parent := ctl.get_parent() as CanvasItem
	var inv := parent.get_global_transform().affine_inverse() if parent != null else Transform2D.IDENTITY
	var col := ctl.get_global_rect()
	var out := default_top
	for n in ctl.get_tree().get_nodes_in_group(GROUP):
		if not (n is CanvasItem) or not (n as CanvasItem).is_visible_in_tree() or not n.has_method("toast_avoid_rect"):
			continue
		var r: Rect2 = n.call("toast_avoid_rect")
		if r.size.x <= 0.0 or r.size.y <= 0.0 or r.position.x >= col.end.x or r.end.x <= col.position.x:
			continue
		out = maxf(out, (inv * Vector2(0.0, r.end.y)).y + 8.0)
	return out
