class_name Toon
extends RefCounted
## Cartoon palette and materials for the 3D world.
##
## Every mesh uses toon shading (a hard light/shade step, like a cartoon) and
## a material shared by colour, so a world of hundreds of small parts stays
## cheap: identical colours become one material and batch together.

# --- Palette: bright, warm, a little pastel -------------------------------
const SKY := Color("#9ED8F5")
const SKY_LOW := Color("#D9F1FB")
const GRASS := Color("#6DB247")
const GRASS_DARK := Color("#5FA23D")
const GRASS_LIGHT := Color("#84C152")
const DIRT := Color("#D9B77E")
const DIRT_DARK := Color("#C49C5E")
const SAND := Color("#EFD9A7")
const ROAD := Color("#545B69")
const ROAD_LINE := Color("#FFE27A")
const ROAD_EDGE := Color("#F4F1EA")
const SIDEWALK := Color("#E9E1CE")
const CONCRETE := Color("#CFC8B8")
const WATER := Color("#5EC3E8")

const WALL := Color("#FFF3DC")
const WALL_BLUE := Color("#DCEBFA")
const ROOF_RED := Color("#E8553D")
const ROOF_BLUE := Color("#3E86D0")
const ROOF_GREEN := Color("#3FA86B")
const ROOF_DARK := Color("#4A5563")
const GLASS := Color("#8FD3F5")
const DOOR := Color("#8E6A4C")
const WHITE := Color("#FBFBF8")
const BLACK := Color("#2B2D35")
const METAL := Color("#C7D0DA")
const METAL_DARK := Color("#8994A3")
const OIL := Color("#2A2A33")
const YELLOW := Color("#FFC531")
const RED := Color("#EC4C3C")

const TRUNK := Color("#8B5A2B")
const LEAF := Color("#4FB04A")
const LEAF_LIGHT := Color("#7CCB4F")
const LEAF_AUTUMN := Color("#F4A63A")
const PINE := Color("#2F8F57")
const ROCK := Color("#A9ADB8")
const FLOWER: Array[Color] = [Color("#FF6B8B"), Color("#FFD93D"), Color("#FFFFFF"), Color("#B98CFF")]

const SKIN: Array[Color] = [Color("#F7CFA8"), Color("#E3AC7E"), Color("#B97E55"), Color("#8A5A3A")]
const HAIR: Array[Color] = [Color("#3B2A20"), Color("#6B4226"), Color("#E3B65A"), Color("#1E1E22"), Color("#B5512E")]
const SHIRT: Array[Color] = [Color("#3E86D0"), Color("#EC4C3C"), Color("#3FA86B"), Color("#FFC531"), Color("#9B6BD8"), Color("#FF8A1E")]
const CAR: Array[Color] = [
	Color("#EC4C3C"), Color("#3E86D0"), Color("#FFC531"), Color("#3FA86B"),
	Color("#9B6BD8"), Color("#FBFBF8"), Color("#FF8A1E"), Color("#4CC3C9"), Color("#FF6B8B"),
]

## Whether shadows and smooth edges are used (a setting for weak phones).
static var high_quality := true

## Company colour on canopies, signs, trucks and work clothes; the player may
## change it (Company > Brand).
static var BRAND := Color("#FF8A1E")
static var BRAND_DARK := Color("#E0661A")

static var _cache: Dictionary = {}


## Returns true when the colour really changed.
static func set_brand(c: Color) -> bool:
	if c.is_equal_approx(BRAND):
		return false
	BRAND = c
	BRAND_DARK = c.darkened(0.15)
	return true


## Shared toon material for a colour. `unshaded` for glowing things (flames,
## lamps) and clouds; `emission` adds a glow on top of the colour.
static func mat(color: Color, unshaded: bool = false, emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [color.to_html(), unshaded, emission]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		m.roughness = 1.0
		m.metallic_specular = 0.0
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	_cache[key] = m
	return m


## Material for baked models: colour comes from the vertices (see Kit.bake).
static func vertex_mat(unshaded: bool = false) -> StandardMaterial3D:
	var key := "vertex|%s" % unshaded
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		m.roughness = 1.0
		m.metallic_specular = 0.0
	_cache[key] = m
	return m


## Same colour, lighter (t > 0) or darker (t < 0).
static func shade(c: Color, t: float) -> Color:
	return c.lightened(t) if t >= 0.0 else c.darkened(-t)


## A deterministic pick from a palette (so the same seed looks the same).
static func pick(palette: Array, seed_value: int) -> Color:
	return palette[posmod(seed_value, palette.size())]
