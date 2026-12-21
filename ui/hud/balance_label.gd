class_name BalanceLabel
extends Label
## Client: the player's own money, always on the HUD, top right (economy slice
## 3, #31), from Galaxy.purse. Nothing until the server has said.

var _galaxy: Galaxy


func _init() -> void:
	name = "BalanceLabel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_top = 8.0
	offset_left = -260.0
	offset_right = -16.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	visible = _galaxy.purse.known
	if visible:
		text = credits(_galaxy.purse.money)


## [param amount] with its thousands apart: "1,234,567 cr".
static func credits(amount: int) -> String:
	var digits := str(absi(amount))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(-3)
	return "%s%s%s cr" % ["-" if amount < 0 else "", digits, out]
