class_name SafeParse
extends RefCounted
## Reads untrusted save data against a template of defaults.


static func num(v: Variant, fallback: float = 0.0, minimum: float = -INF, maximum: float = INF) -> float:
	var f := float(v) if (v is float or v is int) and is_finite(float(v)) else fallback
	return clampf(f, minimum, maximum)


## A copy of `template` with values of the same type taken from `raw`.
## An empty dictionary or an array in the template accepts any plain data.
static func like(template: Variant, raw: Variant) -> Variant:
	if template is Dictionary:
		if not raw is Dictionary:
			return template.duplicate(true)
		if template.is_empty():
			return plain(raw)
		var out := {}
		for k in template:
			out[k] = like(template[k], raw[k]) if raw.has(k) else _copy(template[k])
		return out
	if template is Array:
		return plain(raw) if raw is Array else template.duplicate(true)
	if template is float or template is int:
		var f := num(raw, float(template))
		return int(f) if template is int else f
	return raw if typeof(raw) == typeof(template) else template


## Keeps plain data only: finite numbers, strings, bools, nested containers.
static func plain(v: Variant) -> Variant:
	if v is Dictionary:
		var out := {}
		for k in v:
			var c: Variant = plain(v[k])
			if c != null:
				out[str(k)] = c
		return out
	if v is Array:
		var out := []
		for x in v:
			var c: Variant = plain(x)
			if c != null:
				out.append(c)
		return out
	if v is float or v is int:
		return v if is_finite(float(v)) else 0.0
	return v if v is String or v is bool else null


static func _copy(v: Variant) -> Variant:
	return v.duplicate(true) if v is Dictionary or v is Array else v


## Only the dictionaries of an array (drops anything else).
static func dicts(v: Variant) -> Array:
	return v.filter(func(x: Variant) -> bool: return x is Dictionary) if v is Array else []
