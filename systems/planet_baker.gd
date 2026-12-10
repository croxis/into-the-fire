class_name PlanetBaker
extends RefCounted
## Bakes a procedural BodyLook's surface into an equirectangular texture:
## planet_gen.gdshader drawn once into a SubViewport on the client's GPU, then
## read back with mipmaps. After that the planet is drawn like any textured
## one (planet_body.gdshader). Visuals only: it never touches game state, so
## clients may differ by float rounding. Needs a renderer: nothing on a
## headless machine.

const GEN_SHADER := "res://systems/planet_gen.gdshader"


## True on a machine that draws (not a dedicated server or a headless test).
static func can_bake() -> bool:
	return DisplayServer.get_name() != "headless"


## The baked map for [param look]. [param host] is a node in the tree to
## hang the one-off viewport on. Awaits a couple of frames.
static func bake(host: Node, look: BodyLook) -> Texture2D:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(look.map_width, look.map_width / 2)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	var rect := ColorRect.new()
	rect.size = Vector2(viewport.size)
	rect.material = generator_material(look)
	viewport.add_child(rect)
	host.add_child(viewport)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func generator_material(look: BodyLook) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(GEN_SHADER)
	material.set_shader_parameter("kind", look.kind)
	material.set_shader_parameter("seed_offset", look.seed_offset())
	material.set_shader_parameter("c_low", look.palette_low)
	material.set_shader_parameter("c_mid", look.palette_mid)
	material.set_shader_parameter("c_high", look.palette_high)
	material.set_shader_parameter("c_ocean", look.ocean_color)
	material.set_shader_parameter("sea_level", look.sea_level)
	material.set_shader_parameter("ice_line", look.ice_line)
	material.set_shader_parameter("bands", look.bands)
	return material
