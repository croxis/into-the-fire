extends HBoxContainer
## The Launch button: a ready room console's HUD (bind_console), or the
## passenger HUD of a carrier with no ready room (HudLayer.show_passenger).


signal request_launch


## As a ready room's HUD: Launch asks the server to launch us from its ship.
func bind_console(console: Console) -> void:
	var ship := console.ship()
	if ship:
		request_launch.connect(ship._on_capital_ui_request_launch)  # The passenger HUD's way.


func _on_launch_pressed() -> void:
	Log.log(["Emmit signal: request_launch"], Log.MessageType.INFO)
	emit_signal("request_launch")
