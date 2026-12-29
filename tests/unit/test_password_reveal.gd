extends GutTest
## The menus' password fields are masked, each with an eye button to show it.

const MainMenuScene := preload("res://ui/main_menu/main_menu.tscn")


## The eye button beside [param field], or null.
func _eye_of(field: LineEdit) -> Button:
	for node in field.get_parent().get_children():
		if node is Button and node.get_index() == field.get_index() + 1:
			return node
	return null


func _password_fields(menu: Control) -> Array[Node]:
	return menu.find_children("LineEdit*Pass", "LineEdit", true, false)


func test_every_password_field_in_the_main_menu_is_masked_with_an_eye() -> void:
	var menu: Control = MainMenuScene.instantiate()
	add_child_autofree(menu)
	var fields := _password_fields(menu)
	fields.append_array([menu.load_page.server_password, menu.load_page.player_password])
	assert_eq(fields.size(), 6, "New Game, Join and Load Game: server and player")
	for field: LineEdit in fields:
		assert_true(field.secret, "%s is masked" % field.get_path())
		assert_not_null(_eye_of(field), "%s has an eye" % field.get_path())


## The menu font has no bullet (a masked field looked empty), and draws small
## letters as capitals and some punctuation not at all.
func test_a_password_field_can_draw_its_mask_and_what_is_typed() -> void:
	var page := LoadGamePage.new()
	add_child_autofree(page)
	var field := page.server_password
	var font := field.get_theme_font(&"font")
	for character: String in [field.secret_character, ",", "(", "a", "!"]:
		assert_true(font.has_char(character.unicode_at(0)), "draws %s" % character)
	assert_eq(font, ThemeDB.fallback_font, "capitals and small letters apart")


func test_the_eye_shows_and_masks_the_password() -> void:
	var page := LoadGamePage.new()
	add_child_autofree(page)
	var eye := _eye_of(page.server_password)
	assert_not_null(eye)
	if eye == null:
		return
	eye.button_pressed = true
	assert_false(page.server_password.secret, "shown")
	assert_true(page.player_password.secret, "only its own field")
	eye.button_pressed = false
	assert_true(page.server_password.secret, "masked again")


func test_leaving_the_page_masks_it_again() -> void:
	var page := LoadGamePage.new()
	add_child_autofree(page)
	var eye := _eye_of(page.server_password)
	assert_not_null(eye)
	if eye == null:
		return
	eye.button_pressed = true
	page.visible = false
	assert_true(page.server_password.secret)
	assert_false(eye.button_pressed)
