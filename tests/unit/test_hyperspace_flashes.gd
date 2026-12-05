extends GutTest
## Hyperspace lightning (owner's reference video, 2026-12-05): whole-medium
## flashes, strong and weak, fading in about half a second, often followed by
## a dark spell; "reduce flashes" (owner) makes them dim and gentle.

const FRAME := 1.0 / 60.0


## Runs [param flashes] for [param seconds]; returns every frame's flash level.
func _run(flashes: HyperspaceFlashes, seconds: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in int(seconds / FRAME):
		flashes.advance(FRAME)
		out.append(flashes.flash)
	return out


## Frames where the level jumps up by more than [param jump]: flash onsets.
func _onsets(levels: PackedFloat32Array, jump: float) -> Array:
	var out := []
	for i in range(1, levels.size()):
		if levels[i] - levels[i - 1] > jump:
			out.append(i)
	return out


func test_flashes_come_strong_and_weak_and_fade() -> void:
	var levels := _run(HyperspaceFlashes.new(1234), 60.0)
	var onsets := _onsets(levels, 0.05)
	# 0.6-1.4 s apart: about 60 in a minute.
	assert_between(onsets.size(), 35, 90)
	var strong := onsets.filter(func(i: int) -> bool: return levels[i] > 0.7)
	assert_gt(strong.size(), 10, "some strong")
	assert_lt(strong.size(), onsets.size(), "and some weak")
	assert_lte(Array(levels).max(), 1.0)
	# Half a second after a strong peak it has nearly gone (when no new flash came).
	var faded := 0
	for i in strong:
		if i + 30 < levels.size() and not onsets.any(func(j: int) -> bool: return j > i and j <= i + 30):
			assert_lt(levels[i + 30], levels[i] * 0.15)
			faded += 1
	assert_gt(faded, 0)


func test_never_three_flashes_a_second() -> void:
	# The common photosensitivity limit (e.g. WCAG 2.3.1).
	var onsets := _onsets(_run(HyperspaceFlashes.new(99), 120.0), 0.05)
	for k in range(2, onsets.size()):
		assert_gt(onsets[k] - onsets[k - 2], 60, "no 3 flashes within a second")


func test_strong_flashes_bring_dark_spells() -> void:
	var flashes := HyperspaceFlashes.new(7)
	var darkest := 1.0
	for i in 60 * 60:
		flashes.advance(FRAME)
		darkest = minf(darkest, flashes.dim)
	assert_almost_eq(darkest, flashes.dip_depth, 0.01)


func test_reduced_flashes_are_dim_and_gentle() -> void:
	var flashes := HyperspaceFlashes.new(1234)
	flashes.reduced = true
	var levels := _run(flashes, 60.0)
	assert_lte(Array(levels).max(), flashes.reduced_peak + 0.001)
	assert_gt(Array(levels).max(), 0.1, "still there")
	for i in range(1, levels.size()):
		assert_lt(levels[i] - levels[i - 1], 0.02, "rises over ~0.3 s, no sudden jump")
	var darkest := 1.0
	flashes = HyperspaceFlashes.new(7)
	flashes.reduced = true
	for i in 60 * 60:
		flashes.advance(FRAME)
		darkest = minf(darkest, flashes.dim)
	assert_gte(darkest, flashes.reduced_dip_depth - 0.001, "shallow dark spells")


func test_a_flash_has_a_direction() -> void:
	var flashes := HyperspaceFlashes.new(5)
	_run(flashes, 3.0)
	assert_almost_eq(flashes.direction.length(), 1.0, 0.001)


func test_classic_lights_ships_and_dims_with_the_flash() -> void:
	var style := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as ClassicHyperspace
	assert_not_null(style, "classic is a ClassicHyperspace")
	add_child_autofree(style)
	style.set_process(false)
	var env := (style.get_node("WorldEnvironment") as WorldEnvironment).environment
	var light := style.get_node("FlashLight") as DirectionalLight3D
	var sky := env.sky.sky_material as ShaderMaterial
	assert_false(light.shadow_enabled, "no shadows: the cheap light")
	var calm := env.ambient_light_energy
	style.show_flash(1.0, 1.0, Vector3.RIGHT)
	assert_true(light.visible)
	assert_almost_eq(light.light_energy, style.light_peak, 0.001)
	assert_almost_eq(-light.global_basis.z, Vector3.LEFT, Vector3.ONE * 0.001, "shines from the flash")
	assert_gt(env.ambient_light_energy, calm)
	assert_eq(sky.get_shader_parameter(&"flash"), 1.0)
	style.show_flash(0.0, 0.3, Vector3.RIGHT)
	assert_false(light.visible)
	assert_lt(env.ambient_light_energy, calm)
	assert_almost_eq(sky.get_shader_parameter(&"dim"), 0.3, 0.001)


func test_each_classic_has_its_own_environment() -> void:
	# It changes its environment every frame; the scene's is shared.
	var a := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as ClassicHyperspace
	var b := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as ClassicHyperspace
	add_child_autofree(a)
	add_child_autofree(b)
	var ea := (a.get_node("WorldEnvironment") as WorldEnvironment).environment
	var eb := (b.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_ne(ea, eb)
	assert_ne(ea.sky.sky_material, eb.sky.sky_material)
