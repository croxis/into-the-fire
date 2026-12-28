extends GutTest
## The faction leader's HUD panel (LeaderPanel, #102): shown to a leader aboard a ship with a
## console list, from what the server told their Purse. Structural, as test_access_panel.gd.

const LEADS := {"name": "Interplanetary Expeditions", "share": 10, "cargo_limit": 5000}

var panel: LeaderPanel


func before_each() -> void:
	panel = LeaderPanel.new()
	add_child_autofree(panel)


func _labels() -> Array:
	return panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)


func test_hidden_from_who_leads_nothing() -> void:
	panel.show_terms({})
	assert_false(panel.visible)


func test_a_leader_sees_the_terms() -> void:
	panel.show_terms(LEADS)
	assert_true(panel.visible)
	assert_eq(_labels(), ["You lead Interplanetary Expeditions", "Share of members' profit: 10%",
			"Faction money per member in cargo: 5000 cr"])
	assert_eq([panel.share.min_value, panel.share.max_value], [0.0, 50.0])
	assert_eq([panel.limit.min_value, panel.limit.max_value], [0.0, 50_000.0])


func test_letting_go_of_a_slider_asks_the_server() -> void:
	panel.show_terms(LEADS)
	watch_signals(panel)
	panel.share.value = 20
	assert_signal_not_emitted(panel, "terms_requested", "not while it is dragged")
	assert_eq(_labels()[1], "Share of members' profit: 20%", "but its label follows")
	panel.share.drag_ended.emit(true)
	assert_signal_emitted_with_parameters(panel, "terms_requested", [20, 5000])


func test_news_from_the_server_leaves_a_dragged_slider_alone() -> void:
	panel.show_terms(LEADS)
	panel.limit.drag_started.emit()
	panel.limit.value = 8000
	panel.show_terms(LEADS.merged({"share": 20}, true))  # The answer to the other slider.
	assert_eq([panel.share.value, panel.limit.value], [20.0, 8000.0])
	watch_signals(panel)
	panel.limit.drag_ended.emit(true)
	assert_signal_emitted_with_parameters(panel, "terms_requested", [20, 8000])
	panel.show_terms(LEADS.merged({"share": 30}, true))
	assert_eq(panel.share.value, 30.0, "the server's word is final")


func test_a_limit_of_nothing_says_what_it_means() -> void:
	panel.show_terms(LEADS.merged({"cargo_limit": 0}, true))
	assert_eq(_labels()[2], "Faction money per member in cargo: only you")
