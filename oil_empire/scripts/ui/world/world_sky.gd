class_name WorldSky
extends Node3D
## Day, night and weather of the 3D world. Follows the game clock
## (Clockwork): sun, sky colour, lamp light, snow on the ground. The falling
## rain and snow, fog and wind are drawn by WorldWindow from the smoothed
## amounts here.

## Phase of the day (0 = 6:00), sun energy, sun colour, sky colour, ambient
## energy, how dark it is (lamps).
const KEYS: Array = [
	[0.00, 0.40, Color("#FFC79A"), Color("#F6C9B0"), 0.30, 0.45],
	[0.08, 0.60, Color("#FFE6C4"), Color("#BFE0F2"), 0.32, 0.0],
	[0.16, 0.64, Color("#FFF4E0"), Color("#9ED8F5"), 0.32, 0.0],
	[0.44, 0.64, Color("#FFF4E0"), Color("#9ED8F5"), 0.32, 0.0],
	[0.54, 0.50, Color("#FFB070"), Color("#F7B98C"), 0.30, 0.25],
	[0.62, 0.22, Color("#A99BE0"), Color("#5C6AA8"), 0.30, 0.8],
	[0.70, 0.16, Color("#8FA5E8"), Color("#2E3F70"), 0.34, 1.0],
	[0.93, 0.16, Color("#8FA5E8"), Color("#2E3F70"), 0.34, 1.0],
	[1.00, 0.40, Color("#FFC79A"), Color("#F6C9B0"), 0.30, 0.45],
]
const EASE := 1.2

var sun: DirectionalLight3D
var env: Environment
## Smoothed 0..1 amounts.
var rain := 0.0
var snow := 0.0
var fog := 0.0
var wind := 0.0
var dark := 0.0
var _gray := 0.0
var _heat := 0.0
var _snow_cover: MeshInstance3D
var _cover := 0.0
var _glow_mat: StandardMaterial3D
var _lights: MultiMeshInstance3D
var _first := true


func _init(p_sun: DirectionalLight3D, p_env: Environment, glows: Array[Vector3]) -> void:
	name = "Sky"
	sun = p_sun
	env = p_env
	_build_snow()
	_build_glows(glows)


## Icon for the clock: the weather when there is some, else the time of day.
static func icon(cfg: GameConfig, t: float) -> String:
	var w := Clockwork.weather_at(cfg, t)
	if w["id"] == "sunny":
		return Clockwork.part_at(cfg, t)["icon"]
	return w["icon"]


func _build_snow() -> void:
	_snow_cover = MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(WorldHub.X_MAX - WorldHub.X_MIN + 60, 220)
	_snow_cover.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.97, 1.0, 0.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_snow_cover.material_override = m
	_snow_cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Between the grass and the road surface: roads and water stay clear.
	_snow_cover.position = Vector3((WorldHub.X_MIN + WorldHub.X_MAX) / 2.0, 0.07, 10)
	_snow_cover.visible = false
	add_child(_snow_cover)


## Round pools of warm light on the ground under lamps and signs.
func _build_glows(points: Array[Vector3]) -> void:
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	tex.gradient = g
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow_mat.albedo_texture = tex
	_glow_mat.albedo_color = Color(1.0, 0.78, 0.4, 0.0)
	_glow_mat.no_depth_test = false
	add_child(_pools(points))
	_lights = _pools([])
	add_child(_lights)


## Lights of the player's land, which change as it grows.
func set_lights(points: Array[Vector3]) -> void:
	_fill(_lights.multimesh, points)


func _pools(points: Array[Vector3]) -> MultiMeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = plane
	_fill(mm, points)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _glow_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _fill(mm: MultiMesh, points: Array[Vector3]) -> void:
	mm.instance_count = points.size()
	for i in points.size():
		# y of a point is the size of its light.
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(points[i].y, 1, points[i].y)), Vector3(points[i].x, 0.36, points[i].z)))


## Sky values at a phase of the day.
static func look_at_phase(p: float) -> Dictionary:
	for i in KEYS.size() - 1:
		var a: Array = KEYS[i]
		var b: Array = KEYS[i + 1]
		if p <= float(b[0]):
			var k := smoothstep(float(a[0]), float(b[0]), p)
			return {"sun": lerpf(a[1], b[1], k), "sun_color": (a[2] as Color).lerp(b[2], k), "sky": (a[3] as Color).lerp(b[3], k),
				"ambient": lerpf(a[4], b[4], k), "dark": lerpf(a[5], b[5], k)}
	return look_at_phase(0.0)


func tick(dt: float, attract: bool) -> void:
	var cfg: GameConfig = GameManager.config
	var phase := 0.3
	var weather := "sunny"
	if GameManager.booted and not attract and not Clockwork.data(cfg).is_empty():
		var t := Clockwork.now(GameManager.state)
		phase = Clockwork.day_phase(cfg, t)
		weather = Clockwork.weather_at(cfg, t)["id"]
	var k := 1.0 if _first else 1.0 - exp(-dt * EASE)
	_first = false
	rain = lerpf(rain, float(weather == "rain"), k)
	snow = lerpf(snow, float(weather == "snow"), k)
	fog = lerpf(fog, float(weather == "fog"), k)
	wind = lerpf(wind, float(weather == "wind"), k)
	_heat = lerpf(_heat, float(weather == "hot"), k)
	_gray = lerpf(_gray, {"rain": 0.8, "snow": 0.6, "cloudy": 0.5, "fog": 0.7, "wind": 0.25}.get(weather, 0.0), k)
	_cover = move_toward(_cover, float(weather == "snow"), dt * 0.12)
	var l := look_at_phase(phase)
	dark = clampf(float(l["dark"]) + _gray * 0.12, 0.0, 1.0)
	var gray_sky := Color("#B7C3CF").darkened(float(l["dark"]) * 0.65)
	env.background_color = (l["sky"] as Color).lerp(gray_sky, _gray * 0.75)
	env.ambient_light_energy = float(l["ambient"]) + _gray * 0.05
	sun.light_energy = float(l["sun"]) * (1.0 - _gray * 0.35)
	sun.light_color = (l["sun_color"] as Color).lerp(Color("#FFDB9A"), _heat * 0.5)
	sun.shadow_opacity = 0.5 * (1.0 - _gray * 0.7)
	_glow_mat.albedo_color.a = dark * 0.5
	_snow_cover.visible = _cover > 0.01
	(_snow_cover.material_override as StandardMaterial3D).albedo_color.a = _cover * 0.7
