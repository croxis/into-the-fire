extends GutTest
## Goods and recipes are content (economy slice 2, #30): reached by ID
## (b5:water), never by res:// path, so a mod can add or replace them.

const GOODS := {
	&"b5:water": 1.0,
	&"b5:foodstuffs": 1.0,
	&"b5:luxury_foods": 0.5,
	&"b5:common_ore": 1.0,
	&"b5:rare_ore": 1.0,
	&"b5:quantium_40": 0.1,
	&"b5:machined_parts": 1.0,
}


func test_the_first_goods_are_content() -> void:
	for id: StringName in GOODS:
		var good := Content.registry.good(id)
		assert_not_null(good, "%s is a Good" % id)
		if good:
			assert_almost_eq(good.volume_m3, GOODS[id] as float, 0.0001, "%s volume" % id)
			assert_false(good.display_name.is_empty(), "%s has a name" % id)


func test_every_good_has_sane_prices_and_volume() -> void:
	var ids := Content.registry.ids(&"good")
	assert_gt(ids.size(), 0)
	for id in ids:
		var good := Content.registry.good(id)
		assert_not_null(good, "%s loads as a Good" % id)
		if good:
			assert_eq(good.problems(), PackedStringArray(), String(id))


func test_problems_names_what_is_wrong() -> void:
	var good := Good.new()
	good.display_name = "Test"
	good.volume_m3 = 1.0
	good.min_price = 10
	good.base_price = 20
	good.max_price = 30
	assert_eq(good.problems(), PackedStringArray(), "a good one")
	good.volume_m3 = 0.0
	assert_eq(good.problems().size(), 1, "no volume")
	good.volume_m3 = 0.0000001
	assert_eq(good.problems().size(), 1, "too small for CargoHold's fitting slack")
	good.volume_m3 = 1.0
	good.min_price = 0
	assert_eq(good.problems().size(), 1, "prices are at least 1 (X4 pricing, min 1)")
	good.min_price = 25
	assert_eq(good.problems().size(), 1, "min above base")
	good.min_price = 10
	good.max_price = 15
	assert_eq(good.problems().size(), 1, "max below base")


func test_recipes_are_content_and_name_real_goods() -> void:
	var ids := Content.registry.ids(&"recipe")
	assert_gt(ids.size(), 0)
	for id in ids:
		var recipe := Content.registry.recipe(id)
		assert_not_null(recipe, "%s loads as a Recipe" % id)
		if recipe:
			assert_eq(recipe.problems(Content.registry), PackedStringArray(), String(id))


func test_the_food_chain_recipes() -> void:
	var foodstuffs := Content.registry.recipe(&"b5:make_foodstuffs")
	assert_not_null(foodstuffs)
	if foodstuffs:
		assert_eq(foodstuffs.inputs.keys(), [&"b5:water"])
		assert_eq(foodstuffs.outputs.keys(), [&"b5:foodstuffs"])
	var luxury := Content.registry.recipe(&"b5:make_luxury_foods")
	assert_not_null(luxury)
	if luxury:
		assert_true(luxury.inputs.has(&"b5:water") and luxury.inputs.has(&"b5:foodstuffs"))
		assert_eq(luxury.inputs.size(), 2)
		assert_eq(luxury.outputs.keys(), [&"b5:luxury_foods"])


func test_recipe_problems() -> void:
	var registry := ContentRegistry.new()
	registry.register(&"t:water", &"good", "res://content/goods/water.tres")
	var recipe := Recipe.new()
	recipe.display_name = "Test"
	recipe.inputs = {&"t:water": 2}
	recipe.outputs = {&"t:water": 1}
	recipe.cycle_seconds = 60.0
	assert_eq(recipe.problems(registry), PackedStringArray(), "a good one")
	recipe.outputs = {}
	assert_eq(recipe.problems(registry).size(), 1, "makes nothing")
	recipe.outputs = {&"t:nothing": 1}
	assert_eq(recipe.problems(registry).size(), 1, "not a good")
	recipe.outputs = {&"t:water": 0}
	assert_eq(recipe.problems(registry).size(), 1, "units are at least 1")
	recipe.outputs = {&"t:water": 1}
	recipe.cycle_seconds = 0.0
	assert_eq(recipe.problems(registry).size(), 1, "no cycle time")


func test_asking_for_the_wrong_kind_is_an_error() -> void:
	assert_null(Content.registry.good(&"b5:missing"))
	assert_null(Content.registry.good(&"b5:pve"), "a scenario is not a good")
	assert_null(Content.registry.recipe(&"b5:water"), "a good is not a recipe")
	assert_push_error_count(3)
