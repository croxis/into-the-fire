class_name LeaderPanel
extends VBoxContainer
## Client: for a faction's leader, its share of members' trading profit and how much of its
## money each may have in cargo (#102; owner, 2026-12-28). In HudLayer's left column under the
## access panel, aboard a ship with a console list. Letting go of a slider asks the server
## (Purse.request_terms), which checks who asks; what it says comes back in Purse.leads.

signal terms_requested(share: int, cargo_limit: int)

const INTERVAL := 0.5

var share := _slider(FactionLeaders.MAX_SHARE, 1)
var limit := _slider(FactionLeaders.MAX_CARGO_LIMIT, 500)
var _title := Label.new()
var _share_label := Label.new()
var _limit_label := Label.new()
var _galaxy: Galaxy
var _since := 0.0
var _shown := {}
var _dragged: HSlider


func _init() -> void:
	name = "LeaderPanel"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for label: Label in [_title, _share_label, _limit_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for child: Control in [_title, _share_label, share, _limit_label, limit]:
		add_child(child)
	for slider: HSlider in [share, limit]:
		slider.value_changed.connect(func(_value: float) -> void: _label())
		slider.drag_started.connect(func() -> void: _dragged = slider)
		slider.drag_ended.connect(func(changed: bool) -> void:
			_dragged = null
			if changed:
				terms_requested.emit(int(share.value), int(limit.value)))


func _ready() -> void:
	_galaxy = Galaxy.find_for(self)
	if _galaxy:
		terms_requested.connect(func(new_share: int, cargo_limit: int) -> void:
			_galaxy.purse.request_terms.rpc_id(1, new_share, cargo_limit))
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var ship := me.current_ship if me else null
	show_terms(_galaxy.purse.leads if ship and ConsolePanel.shows_for(ship) else {})


## Shows [param leads] (Purse.leads; {}: hidden). The slider being dragged is left alone.
func show_terms(leads: Dictionary) -> void:
	visible = not leads.is_empty()
	if leads == _shown:
		return
	_shown = leads.duplicate()
	if leads.is_empty():
		return
	_title.text = "You lead %s" % leads.name
	if _dragged != share:
		share.set_value_no_signal(leads.share)
	if _dragged != limit:
		limit.set_value_no_signal(leads.cargo_limit)
	_label()


func _label() -> void:
	_share_label.text = "Share of members' profit: %d%%" % int(share.value)
	_limit_label.text = "Faction money per member in cargo: %s" \
			% ("%d cr" % int(limit.value) if limit.value > 0 else "only you")


static func _slider(most: int, step: int) -> HSlider:
	var slider := HSlider.new()
	slider.max_value = most
	slider.step = step
	slider.scrollable = false  # The wheel would change it without letting go.
	slider.focus_mode = Control.FOCUS_NONE  # The arrow keys are flight controls.
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	return slider
