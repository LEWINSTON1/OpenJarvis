class_name AdProvider
extends RefCounted
## What the game needs from an advertising SDK. This base class is "no ads":
## it is never ready, so the game shows no ad buttons at all. A real
## provider (AdMob plugin) extends it and emits `rewarded` only from the
## SDK's own "user earned reward" callback.

signal rewarded(ticket: int)
## The video window is gone (after a reward, or instead of one).
signal closed(ticket: int)
signal failed(ticket: int)
signal ready_changed


func is_ready() -> bool:
	return false


func load_ad() -> void:
	pass


## Shows a video for `ticket`. The base class cannot: it reports a failure.
func show_ad(ticket: int) -> void:
	failed.emit(ticket)
