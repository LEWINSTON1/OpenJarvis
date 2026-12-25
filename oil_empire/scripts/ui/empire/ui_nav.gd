class_name UINav
extends RefCounted
## Lets cards deep in a page open a screen or a dialog. The main scene sets
## `main`; without it (a component shown alone) calls do nothing.

static var main: Control


## Opens a dialog or sheet above everything.
static func open(dialog: Control) -> void:
	if is_instance_valid(main):
		main.open_dialog(dialog)
	else:
		dialog.queue_free()


## target: a screen id, "cafe", or a company page as "company:<page>".
static func go(target: String) -> void:
	if is_instance_valid(main):
		main.go_to(target)


static func safe_top() -> float:
	return main.safe_top if is_instance_valid(main) else 0.0
