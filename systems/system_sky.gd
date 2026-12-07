class_name SystemSky
extends Node3D
## Client: a star system's light and bodies, from its Ephemeris (star systems
## step 5; owner 2026-12-06). Nothing on headless machines.
##
## - The sun: a DirectionalLight3D shining from the system's star at the eye,
##   dimmed by how much of the star's disc a body covers from there (eclipse):
##   Babylon 5 crosses Epsilon III's shadow. Worked out from the bodies' sizes,
##   not shadow maps, which can't reach across planets.
## - The sun's halo: a glow round its true-size disc (0.37 degrees from
##   Ran: a few pixels), a fixed size on screen, drawn with the star so bodies
##   in front hide it. It fades in eclipse to a faint corona.
## - A background nebula, where a system has one: a fill light in its colour
##   from its direction (as test_system's). None: space stays near black.
## - A reflection sky: a dim panorama that metal reflects (Starfury hulls are
##   fully metallic, and stayed dark in full sun with nothing to reflect). Not
##   drawn: the star field draws the sky. No ambient light from it either, so
##   eclipses stay dark (owner 2026-12-06).
## - Bodies (the star, planets, moons) are drawn as impostors: at their true
##   direction from the eye, between IMPOSTOR_NEAR and IMPOSTOR_FAR (further
##   for further bodies, so a moon in front of its planet stays in front),
##   shrunk to keep their true size on screen. Epsilon III is 33,000 km from
##   Babylon 5; drawn there it would be past any camera's far plane. Nearer
##   than IMPOSTOR_NEAR, a body is drawn where it is. Ships further than a body
##   is drawn, in front of it, are hidden by it.
##   Why 200 km at most: in a window, at 500 km the depth buffer no longer
##   kept the planet in front of the star and the star field; 200 km was
##   right (2026-12-06, tests/_look screenshots).
##
## The eye is the zone's current camera as ZoneView draws it; time is the
## rails' (Galaxy.rails_tick), so bodies match the stations on rails.

## Bodies further than this (metres) are drawn between it and IMPOSTOR_FAR,
## by the log of their true distance; nearer, where they are.
const IMPOSTOR_NEAR := 100000.0
## The furthest a body is drawn. Inside ZoneView's far plane (MIN_FAR).
const IMPOSTOR_FAR := 200000.0
## True distances from IMPOSTOR_NEAR up to this many times it fill that band
## (100 km x 1e7 = 6.7 AU); further ones are drawn at IMPOSTOR_FAR.
const IMPOSTOR_SPAN := 1e7
## Bodies smaller than this (km) don't eclipse the sun: a station's shadow
## darkens only what is near it, which shadow maps draw; an eclipse here dims
## the whole zone's light.
const MIN_ECLIPSE_RADIUS_KM := 100.0
## Ambient light (linear) kept with a reflection sky. Godot's specular
## occlusion scales reflections by the ambient light's brightness
## (scene_forward_clustered.glsl): at 0 metal reflects nothing at all. For
## Starfury metal (roughness 0.55) 0.028 lets them through whole; fully
## metallic hulls take no diffuse ambient, and the rest gets 3%.
const REFLECTION_AMBIENT := 0.03

## The look of each body, by its id in the system's CelestialSystem: a scene
## whose root is a mesh (any size: scaled to the body's radius_km). A body
## without one isn't drawn.
@export var body_scenes: Dictionary[StringName, PackedScene] = {}
@export var sun_color := Color(1.0, 0.93, 0.86)
@export var sun_energy := 1.0
## The sun's halo: its radius on screen (degrees), whatever the distance.
@export var sun_halo_degrees := 4.0
## What metal reflects (an equirectangular panorama), or none.
@export var reflection_sky: Texture2D
@export var reflection_energy := 1.0
## The background nebula's fill light; energy 0: none (realistic near black).
@export var nebula_color := Color(0.36, 0.22, 1.0)
@export var nebula_energy := 0.0
## Where the nebula is, seen from the system (any length).
@export var nebula_direction := Vector3(0, 0, -1)

var sun: DirectionalLight3D
var nebula: DirectionalLight3D
var halo: MeshInstance3D
var _star: StringName
## Body id -> [holder Node3D, the scene's own radius in its units].
var _visuals := {}
var _bodies_made := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	build()


## Makes the lights and environment (_ready, on drawing machines). Bodies
## come with the first update: Godot readies a node's children before it, so
## the system has no Ephemeris yet here.
func build() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = sun_color
	sun.light_energy = sun_energy
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 2000.0
	add_child(sun)
	if nebula_energy > 0.0:
		nebula = DirectionalLight3D.new()
		nebula.name = "Nebula"
		nebula.light_color = nebula_color
		nebula.light_energy = nebula_energy
		nebula.basis = _facing(-nebula_direction)  # Shines from the nebula.
		add_child(nebula)
	var environment := WorldEnvironment.new()
	environment.name = "WorldEnvironment"
	environment.environment = space_environment(reflection_sky, reflection_energy)
	add_child(environment)
	halo = MeshInstance3D.new()
	halo.name = "SunHalo"
	halo.mesh = QuadMesh.new()  # 1 x 1: scaled each update.
	halo.material_override = _halo_material(sun_color)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)


func _make_bodies(ephemeris: Ephemeris) -> void:
	_bodies_made = true
	_star = root_body(ephemeris)
	for id in body_scenes:
		var visual := body_scenes[id].instantiate() as Node3D
		if visual == null or ephemeris.system.find(id) == null:
			continue
		var holder := Node3D.new()
		holder.name = String(id)
		add_child(holder)
		holder.add_child(visual)
		for g in [visual] + visual.find_children("*", "GeometryInstance3D", true, false):
			if g is GeometryInstance3D:
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visuals[id] = [holder, scene_radius(visual)]


## Space without a sky: black, no ambient light (the star field draws the
## stars; a nebula, if any, is its fill light). [param reflections], if
## given, is reflected by metal at [param energy], and nothing else (with a
## whisper of ambient light: REFLECTION_AMBIENT).
static func space_environment(reflections: Texture2D = null, energy := 1.0) -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color.BLACK
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.BLACK
	e.ambient_light_energy = 0.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	if reflections:
		var panorama := PanoramaSkyMaterial.new()
		panorama.panorama = reflections
		panorama.energy_multiplier = energy
		e.sky = Sky.new()
		e.sky.sky_material = panorama
		e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		e.ambient_light_color = Color(REFLECTION_AMBIENT, REFLECTION_AMBIENT, REFLECTION_AMBIENT).linear_to_srgb()
		e.ambient_light_energy = 1.0
	return e


## A soft round glow added over what is behind it. _place_halo turns it to
## the eye: the material's billboard works in single-precision floats, which
## put it about a degree off the star at Ran's 1.6e11 m.
static func _halo_material(color: Color) -> StandardMaterial3D:
	var gradient := Gradient.new()
	# Offsets are fractions of the halo's radius (sun_halo_degrees); the
	# disc is about 0.05 of it from Ran. Added in linear light, so the tail
	# must fall far: 1% linear already shows as a grey disc on screen.
	gradient.offsets = PackedFloat32Array([0.0, 0.05, 0.1, 0.2, 0.4, 0.7, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.6),
			Color(1, 1, 1, 0.15), Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.004),
			Color(1, 1, 1, 0.0005), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.use_hdr = true  # 8 bits drew rings in the tail.
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.albedo_texture = texture
	m.albedo_color = color
	return m


func _process(_delta: float) -> void:
	var ephemeris := _ephemeris()
	var camera := get_viewport().get_camera_3d()
	if ephemeris == null or camera == null:
		return
	update(ephemeris, ZoneView.eye_of(camera).origin, System.seconds_at(Galaxy.rails_tick(self)))


## Aims the sun and places the bodies for an eye at [param eye] at time
## [param t] (seconds).
func update(ephemeris: Ephemeris, eye: Vector3, t: float) -> void:
	if not _bodies_made:
		_make_bodies(ephemeris)
	var star := ephemeris.position_of(_star, t)
	if sun:
		sun.global_basis = _facing(eye - star)
		var lit := 1.0 - eclipse(ephemeris, _star, eye, t)
		sun.light_energy = sun_energy * lit
		_place_halo(eye, star, lit)
	for id in _visuals:
		var holder: Node3D = _visuals[id][0]
		var radius := ephemeris.system.find(id).radius_km * 1000.0
		holder.global_transform = impostor(eye, ephemeris.position_of(id, t), radius / _visuals[id][1])


## The halo where the star is drawn, sun_halo_degrees across on screen;
## [param lit]: how much of the star shows (a faint corona at none).
func _place_halo(eye: Vector3, star: Vector3, lit: float) -> void:
	if halo == null:
		return
	var d := maxf(eye.distance_to(star), 1e-9)
	var drawn := drawn_distance(d)
	var across := 2.0 * tan(deg_to_rad(sun_halo_degrees)) * drawn
	var facing := _facing(star - eye).scaled_local(Vector3.ONE * across)
	halo.global_transform = Transform3D(facing, eye + (star - eye) * (drawn / d))
	(halo.material_override as StandardMaterial3D).albedo_color.a = lerpf(0.15, 1.0, lit)


## Where to draw a body at [param at] seen from [param eye], with
## [param scale] its true size: at drawn_distance along the same line, scaled
## so it looks the same size.
static func impostor(eye: Vector3, at: Vector3, scale: float) -> Transform3D:
	var offset := at - eye
	var d := maxf(offset.length(), 1e-9)
	var k := drawn_distance(d) / d
	return Transform3D(Basis.from_scale(Vector3.ONE * scale * k), eye + offset * k)


## How far from the eye a body [param d] metres away is drawn: d up to
## IMPOSTOR_NEAR, then rising with log(d) to IMPOSTOR_FAR, so nearer bodies
## are always drawn nearer.
static func drawn_distance(d: float) -> float:
	if d <= IMPOSTOR_NEAR:
		return d
	var u := clampf(log(d / IMPOSTOR_NEAR) / log(IMPOSTOR_SPAN), 0.0, 1.0)
	return IMPOSTOR_NEAR + (IMPOSTOR_FAR - IMPOSTOR_NEAR) * u


## How much of the star's disc (0 to 1) the bodies nearer than it cover, seen
## from [param eye]: the most any one covers. Stations don't count
## (MIN_ECLIPSE_RADIUS_KM).
static func eclipse(ephemeris: Ephemeris, star_id: StringName, eye: Vector3, t: float) -> float:
	var star := ephemeris.system.find(star_id)
	var star_at := ephemeris.position_of(star_id, t)
	var most := 0.0
	for body in ephemeris.system.bodies:
		if body.id == star_id or body.radius_km < MIN_ECLIPSE_RADIUS_KM:
			continue
		most = maxf(most, covered(eye, star_at, star.radius_km * 1000.0,
				ephemeris.position_of(body.id, t), body.radius_km * 1000.0))
	return most


## The part of a disc of radius [param star_r] at [param star_at] that one of
## [param body_r] at [param body_at] covers, seen from [param eye]: the overlap
## of their apparent discs (angles; flat geometry is close enough for this).
static func covered(eye: Vector3, star_at: Vector3, star_r: float, body_at: Vector3, body_r: float) -> float:
	var to_star := star_at - eye
	var to_body := body_at - eye
	if to_body.length() >= to_star.length():
		return 0.0  # Behind the star (or level with it).
	if to_body.length() <= body_r:
		return 1.0  # Inside the body.
	var r1 := asin(minf(1.0, star_r / to_star.length()))
	var r2 := asin(minf(1.0, body_r / to_body.length()))
	var c := to_star.angle_to(to_body)
	if c >= r1 + r2:
		return 0.0
	if c <= absf(r2 - r1):
		return 1.0 if r2 >= r1 else (r2 * r2) / (r1 * r1)
	var area := r1 * r1 * acos(clampf((c * c + r1 * r1 - r2 * r2) / (2.0 * c * r1), -1.0, 1.0)) \
			+ r2 * r2 * acos(clampf((c * c + r2 * r2 - r1 * r1) / (2.0 * c * r2), -1.0, 1.0)) \
			- 0.5 * sqrt(maxf(0.0, (-c + r1 + r2) * (c + r1 - r2) * (c - r1 + r2) * (c + r1 + r2)))
	return clampf(area / (PI * r1 * r1), 0.0, 1.0)


## The body at the root of the system (its star).
static func root_body(ephemeris: Ephemeris) -> StringName:
	for body in ephemeris.system.bodies:
		if body.parent_id == &"":
			return body.id
	return &""


## A scene's radius in its own units: its root mesh's bounds, times the root's
## scale (Epsilon III's scene: a 0.5 sphere scaled by 100).
static func scene_radius(visual: Node3D) -> float:
	var g := visual as VisualInstance3D
	if g == null:
		return 1.0
	var r := g.get_aabb().size.x * 0.5 * visual.scale.x
	return r if r > 0.0 else 1.0


## A basis whose -Z (where a light shines) points along [param direction].
static func _facing(direction: Vector3) -> Basis:
	var d := direction.normalized()
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	return Basis.looking_at(d, up)


func _ephemeris() -> Ephemeris:
	var system := get_parent() as System
	var ephemeris := system.ephemeris if system else null
	return ephemeris if ephemeris and ephemeris.valid else null
