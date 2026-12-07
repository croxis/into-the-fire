extends GutTest
## SystemSky (star systems step 5): the sun shines from the system's star and
## dims when a body covers it; bodies are drawn as impostors at their true
## direction and apparent size, no further than IMPOSTOR_FAR. Ran:
## Epsilon Eridani (radius 514,818 km) 1.058 AU out, Epsilon III (4,778 km)
## with Babylon 5 33,000 km from it.

var system: System
var sky: SystemSky


func before_each() -> void:
	system = Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	sky = system.get_node("SystemSky") as SystemSky
	sky.build()  # Headless: _ready builds nothing.


func _at(id: StringName) -> Vector3:
	return system.ephemeris.position_of(id, 0.0)


## A point [param metres] from Epsilon III, on the side facing the star
## (sunward true) or away from it.
func _by_epsilon_iii(metres: float, sunward: bool) -> Vector3:
	var to_star := (_at(&"epsilon_eridani") - _at(&"epsilon_iii")).normalized()
	return _at(&"epsilon_iii") + to_star * metres * (1.0 if sunward else -1.0)


func test_a_far_body_is_drawn_nearer_at_the_same_size_on_screen() -> void:
	var eye := Vector3(1e11, 0, 0)
	var at := eye + Vector3(0, 0, -33e6)
	var t := SystemSky.impostor(eye, at, 4.778e6)
	assert_almost_eq(t.origin.distance_to(eye), SystemSky.drawn_distance(33e6), 1e-3)
	assert_between(t.origin.distance_to(eye), SystemSky.IMPOSTOR_NEAR, SystemSky.IMPOSTOR_FAR)
	assert_almost_eq((t.origin - eye).normalized(), Vector3(0, 0, -1), Vector3.ONE * 1e-9, "same direction")
	var drawn_angle := t.basis.get_scale().x / t.origin.distance_to(eye)
	assert_almost_eq(drawn_angle, 4.778e6 / 33e6, 1e-9, "same size on screen")


func test_a_near_body_is_drawn_where_it_is() -> void:
	var t := SystemSky.impostor(Vector3.ZERO, Vector3(0, 0, -1000), 2.0)
	assert_eq(t.origin, Vector3(0, 0, -1000))
	assert_almost_eq(t.basis.get_scale(), Vector3.ONE * 2.0, Vector3.ONE * 1e-9)


func test_how_much_of_the_star_a_body_covers() -> void:
	var star := Vector3(0, 0, -1000)
	assert_eq(SystemSky.covered(Vector3.ZERO, star, 10.0, Vector3(0, 0, -100), 5.0), 1.0, "right in front, wider")
	assert_eq(SystemSky.covered(Vector3.ZERO, star, 10.0, Vector3(50, 0, -100), 5.0), 0.0, "off to one side")
	assert_eq(SystemSky.covered(Vector3.ZERO, star, 10.0, Vector3(0, 0, -2000), 500.0), 0.0, "behind it")
	var half := SystemSky.covered(Vector3.ZERO, star, 10.0, Vector3(0, 0, -500), 1.0)
	assert_almost_eq(half, 0.04, 0.001, "a smaller disc in front covers its share")
	var edge := SystemSky.covered(Vector3.ZERO, star, 10.0, Vector3(1, 0, -100), 1.0)
	assert_almost_eq(edge, (2.0 * acos(0.5) - sqrt(3.0) / 2.0) / PI, 0.001, "a twin disc offset by its radius: 39%")


func test_behind_epsilon_iii_the_sun_is_gone_and_in_front_it_shines() -> void:
	var e := system.ephemeris
	assert_eq(SystemSky.eclipse(e, &"epsilon_eridani", _by_epsilon_iii(20e6, false), 0.0), 1.0, "in its shadow")
	assert_eq(SystemSky.eclipse(e, &"epsilon_eridani", _by_epsilon_iii(20e6, true), 0.0), 0.0, "on its day side")
	sky.update(e, _by_epsilon_iii(20e6, false), 0.0)
	assert_eq(sky.sun.light_energy, 0.0, "the sun light dims with it")
	sky.update(e, _by_epsilon_iii(20e6, true), 0.0)
	assert_eq(sky.sun.light_energy, sky.sun_energy)


func test_stations_do_not_eclipse_the_sun() -> void:
	# B5 (radius 4 km) counted as a body: from inside it, or anywhere behind it,
	# the whole zone went dark. Shadow maps shade near stations instead.
	var b5 := _at(&"babylon_5")
	var away := (b5 - _at(&"epsilon_eridani")).normalized()
	for eye in [b5, b5 + away * 20e3]:
		assert_eq(SystemSky.eclipse(system.ephemeris, &"epsilon_eridani", eye, 0.0), 0.0)


func test_the_sun_shines_from_the_star() -> void:
	var eye := _at(&"babylon_5")
	sky.update(system.ephemeris, eye, 0.0)
	var shines := -sky.sun.global_basis.z
	assert_almost_eq(shines, (eye - _at(&"epsilon_eridani")).normalized(), Vector3.ONE * 1e-6)


func test_epsilon_iii_is_drawn_from_babylon_5_at_its_true_size() -> void:
	var eye := _at(&"babylon_5")
	sky.update(system.ephemeris, eye, 0.0)
	var visual := sky.get_node("epsilon_iii") as Node3D
	var to_planet := _at(&"epsilon_iii") - eye
	var drawn := SystemSky.drawn_distance(to_planet.length())
	assert_almost_eq(visual.global_position.distance_to(eye), drawn, 1e-3)
	assert_almost_eq((visual.global_position - eye).normalized(), to_planet.normalized(), Vector3.ONE * 1e-9)
	var mesh := visual.get_child(0) as MeshInstance3D
	var drawn_radius := mesh.get_aabb().size.x * 0.5 * (mesh.global_basis.get_scale().x)
	assert_almost_eq(drawn_radius / drawn, 4.778e6 / to_planet.length(), 1e-6,
			"about 16 degrees across, as from B5")
	assert_eq(mesh.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow maps at planet scale")


func test_space_is_black_without_a_nebula() -> void:
	var e := SystemSky.space_environment()
	assert_eq(e.background_color, Color.BLACK)
	assert_eq(e.ambient_light_energy, 0.0)
	assert_null(sky.nebula, "Ran has no nebula")


func test_a_reflection_sky_gives_metal_something_to_reflect() -> void:
	# Starfury hulls are fully metallic: with nothing to reflect they stayed
	# dark in full sun (owner 2026-12-06: faint sky reflections). The sky is
	# reflected only; the background stays black and there is no ambient.
	var panorama := GradientTexture2D.new()
	var e := SystemSky.space_environment(panorama, 0.5)
	assert_eq(e.reflected_light_source, Environment.REFLECTION_SOURCE_SKY)
	assert_eq((e.sky.sky_material as PanoramaSkyMaterial).panorama, panorama)
	assert_eq((e.sky.sky_material as PanoramaSkyMaterial).energy_multiplier, 0.5)
	assert_eq(e.background_mode, Environment.BG_COLOR, "the star field draws the sky")
	assert_eq(e.background_color, Color.BLACK)
	assert_almost_eq(e.ambient_light_color.srgb_to_linear().r * e.ambient_light_energy,
			SystemSky.REFLECTION_AMBIENT, 1e-4,
			"a whisper: Godot scales reflections by ambient light, so 0 hid them")
	assert_lt(SystemSky.REFLECTION_AMBIENT, 0.05, "eclipses stay near black")


func test_ran_reflects_its_panorama() -> void:
	assert_not_null(sky.reflection_sky)
	var e := (sky.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_eq(e.reflected_light_source, Environment.REFLECTION_SOURCE_SKY)


func test_the_sun_has_a_halo_round_its_true_disc() -> void:
	var eye := _at(&"babylon_5")
	sky.update(system.ephemeris, eye, 0.0)
	var to_star := _at(&"epsilon_eridani") - eye
	var at := sky.halo.global_position - eye
	assert_almost_eq(at.normalized(), to_star.normalized(), Vector3.ONE * 1e-9, "on the star")
	assert_almost_eq(at.length(), SystemSky.drawn_distance(to_star.length()), 1e-3, "drawn with the star")
	var across := (sky.halo.mesh as QuadMesh).size.x * sky.halo.global_basis.get_scale().x
	assert_almost_eq(across / at.length(), 2.0 * tan(deg_to_rad(sky.sun_halo_degrees)), 1e-6,
			"the same size on screen from anywhere")
	assert_eq(sky.halo.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_almost_eq(sky.halo.global_basis.z.normalized(), -to_star.normalized(), Vector3.ONE * 1e-9,
			"faces the eye (turned here: the material's billboard drifted a degree at Ran's coordinates)")


func test_the_halo_fades_to_a_faint_corona_in_eclipse() -> void:
	sky.update(system.ephemeris, _by_epsilon_iii(20e6, true), 0.0)
	var lit := (sky.halo.material_override as StandardMaterial3D).albedo_color.a
	sky.update(system.ephemeris, _by_epsilon_iii(20e6, false), 0.0)
	var hidden := (sky.halo.material_override as StandardMaterial3D).albedo_color.a
	assert_eq(lit, 1.0)
	assert_between(hidden, 0.05, 0.5, "dimmed, not gone")


func test_a_nebula_is_a_fill_light_from_its_direction() -> void:
	var other := SystemSky.new()
	other.nebula_energy = 0.1
	other.nebula_direction = Vector3(1, 0, 0)
	add_child_autofree(other)
	other.build()
	assert_not_null(other.nebula)
	assert_almost_eq(-other.nebula.basis.z, Vector3(-1, 0, 0), Vector3.ONE * 1e-6, "shining from +x")


func test_bodies_are_drawn_inside_the_far_plane() -> void:
	assert_lt(SystemSky.IMPOSTOR_FAR, ZoneView.MIN_FAR)


func test_nearer_bodies_are_drawn_nearer() -> void:
	# All at one distance, a moon in front of its planet could be drawn behind it.
	var last := 0.0
	for d in [5e4, 1e5, 4e5, 3.3e7, 3.4e7, 1.58e11, 1e13]:
		var drawn := SystemSky.drawn_distance(d)
		assert_gte(drawn, last, "%s m" % d)
		last = drawn
	assert_eq(SystemSky.drawn_distance(5e4), 5e4, "near: where it is")
	assert_gt(SystemSky.drawn_distance(3.4e7), SystemSky.drawn_distance(3.3e7) + 10.0, "a km apart at least")
	assert_lt(SystemSky.drawn_distance(1.58e11), SystemSky.IMPOSTOR_FAR, "the star, inside the band")


func test_bodies_appear_though_the_system_is_ready_after_the_sky() -> void:
	# Godot readies children first: built in _ready, the sky found no
	# Ephemeris yet and drew no bodies (seen in a window, 2026-12-06).
	var fresh := Content.instantiate(&"b5:ran") as System
	var fresh_sky := fresh.get_node("SystemSky") as SystemSky
	fresh_sky.build()  # As _ready does, before the system has its bodies.
	add_child_autofree(fresh)
	fresh_sky.update(fresh.ephemeris, fresh.ephemeris.position_of(&"babylon_5", 0.0), 0.0)
	assert_not_null(fresh_sky.get_node_or_null("epsilon_iii"), "made once the Ephemeris is there")

