class_name SupplyLabel
extends Label
## Client: a warning while the ship or station the player is aboard is short of
## supplies (LifeSupport, economy slice 6), from what the server tells them
## (Purse.short_of). Steady, never flashing.

var _galaxy: Galaxy


func _init() -> void:
	name = "SupplyLabel"
	visible = false
	modulate = Color(1.0, 0.7, 0.3)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 24.0  # Between the wave countdown and DockStatusLabel.
	offset_left = -260.0
	offset_right = 260.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	text = text_for(_galaxy.purse.short_of)
	visible = text != ""


## The warning for [param goods] (IDs) it has none of; "" for none.
static func text_for(goods: Array) -> String:
	if goods.is_empty():
		return ""
	var names := goods.map(func(id: StringName) -> String:
			var good := Content.registry.good(id)
			return good.display_name if good else String(id))
	return "Short of supplies: no %s aboard" % " or ".join(names)
