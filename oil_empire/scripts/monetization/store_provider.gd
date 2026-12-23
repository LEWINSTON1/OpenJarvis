class_name StoreProvider
extends RefCounted
## What the game needs from a store SDK (Google Play Billing). This base
## class is "no store": the game then has no shop at all.

## Only after the store confirmed a completed purchase.
signal purchase_verified(product_id: String, purchase_token: String)


func is_available() -> bool:
	return false


func purchase(_product_id: String) -> void:
	pass


## Tells the store that the purchase was paid out (consume / acknowledge).
func finish(_product_id: String, _purchase_token: String) -> void:
	pass
