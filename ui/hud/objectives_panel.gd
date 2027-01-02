class_name ObjectivesPanel
extends VBoxContainer
## Client: the player's objectives, top right on the HUD (HudLayer). Their
## current objective with Drop, then orders given to them and the postings open
## to their side, with Accept, and the goods contracts their side may deliver
## to, which nobody claims, so they have no button and always show. Read from this machine's objective board: on a client the mirror
## WorldReplicator keeps; on a host, the world's own. Accept and Drop go to the
## server (WorldReplicator.request_claim / request_release), which checks them.

signal accept_requested(id: int)
signal drop_requested(id: int)

## How often it looks for changes, in seconds.
const INTERVAL := 0.5
## In front of a wing mission, to tell it from the rest at a glance (owner, 2027-01-01): U+1FABD, a wing.
const WING := "\U01FABD"

var _galaxy: Galaxy
var _since := 0.0
var _shown_hash := 0


func _init() -> void:
	name = "ObjectivesPanel"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 300 px wide, 16 px in from the top-right corner. Offsets from the anchor,
	# not position: position counts from the top-left, which put it off screen.
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_left = -316.0
	offset_right = -16.0
	offset_top = 16.0
	_galaxy = Galaxy.find_for(self)
	if _galaxy:
		accept_requested.connect(_galaxy.replicator.request_claim)
		drop_requested.connect(_galaxy.replicator.request_release)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var character := _galaxy.zones.player_character(LocalGameManager.player_id)
	if character == null:
		_show_nothing()
		return
	refresh(_galaxy.state.objectives, character, _galaxy.factions, _galaxy.purse.must_dock)


## Shows [param character]'s objectives from [param board]: rebuilt only when
## something it shows changed, so buttons stay put under the mouse. With
## [param must_dock] (PatrolShifts) a patrol says to dock instead of offering Accept.
func refresh(board: ObjectiveBoard, character: Character, registry: FactionRegistry, must_dock := false) -> void:
	var mine := board.claimed_by(character.pilot_id)
	var orders: Array[Objective] = board.assigned_to(character.pilot_id).filter(
			func(o: Objective) -> bool: return not o in mine)
	var open: Array[Objective] = []
	if mine.is_empty() and character.faction:
		open = board.open_for(character.faction, registry, character.wing_carrier_id,
				character.cover_faction(), true).filter(
				func(o: Objective) -> bool: return not o.is_contract() and o.is_shown_to(character))
	var contracts: Array[Objective] = []
	if character.faction:
		contracts = board.open_for(character.faction, registry, character.wing_carrier_id,
				character.cover_faction(), true).filter(
				func(o: Objective) -> bool: return o.is_contract())
	var h := var_to_str([must_dock, open.map(func(o: Objective) -> bool: return o.rank_allows(character)), (mine + open).map(_minutes_left), mine.map(func(o: Objective) -> Dictionary: return o.to_data()),
			orders.map(func(o: Objective) -> Dictionary: return o.to_data()),
			open.map(func(o: Objective) -> Dictionary: return o.to_data()),
			contracts.map(func(o: Objective) -> Dictionary: return o.to_data())]).hash()
	if h == _shown_hash and get_child_count() > 0:
		return
	_shown_hash = h
	_clear()
	visible = not (mine.is_empty() and orders.is_empty() and open.is_empty() and contracts.is_empty())
	for o in mine:
		_title("Objective")
		_row(o, "Drop", drop_requested)
	if not orders.is_empty() and mine.is_empty():
		_title("Orders")
		for o in orders:
			_offer(o, must_dock)
	if not open.is_empty():
		_title("Open for your side")
		for o in open:
			if o.rank_allows(character):
				_offer(o, must_dock)
			else:
				_text(o, self, "needs a %s" % o.params.min_rank)
	if not contracts.is_empty():
		_title("Deliveries wanted")
		for o in contracts:
			_text(o, self)


func _show_nothing() -> void:
	if get_child_count() > 0:
		_clear()
	_shown_hash = 0
	visible = false


func _title(text: String) -> void:
	var label := Label.new()
	label.text = text
	add_child(label)


## [param o] with Accept; a patrol with what to do first instead, for a player who
## [param must_dock].
func _offer(o: Objective, must_dock: bool) -> void:
	if not (must_dock and PatrolShifts.waits_for_docking(o)):
		_row(o, "Accept", accept_requested, ("Join" if o.is_led() else "Lead") \
				if o.type == Objective.Type.WING_MISSION else "Accept")
		return
	_text(o, self)
	_title("Dock to take another patrol")


func _row(o: Objective, action: String, requested: Signal, text := action) -> void:
	var row := HBoxContainer.new()
	_text(o, row)
	var button := Button.new()
	button.name = "%s%d" % [action, o.id]
	button.text = text
	button.pressed.connect(func() -> void: requested.emit(o.id))
	row.add_child(button)
	add_child(row)


## [param o] in words, into [param into]: a contract's units delivered and
## what each pays, else its claims and what it pays in all. [param needs]: what a wing mission nobody leads waits for.
func _text(o: Objective, into: Control, needs := "needs a leader") -> void:
	var label := Label.new()
	if o.is_contract():
		label.text = "%s (%d/%d), +%s each" % [o.description, o.delivered, o.units, BalanceLabel.credits(o.reward)]
	else:
		var left := _minutes_left(o)
		# The players' patrol has room for everyone: who is on it, not out of how many.
		label.text = "%s (%d flying)" % [o.description, o.claims.size()] if o.is_for_players() \
				else "%s (%d/%d)" % [o.description, o.claims.size(), o.slots]
		if o.type == Objective.Type.WING_MISSION:
			label.text = "%s (%s)" % [o.description, needs] if not o.is_led() else "%s, led by %s (%d flying)%s" % [
					o.description, o.params.leader, int(o.params.get("pilots", o.claims.size())), ", %d min left" % left if left >= 0 else ""]
			if can_draw(WING, get_theme_font(&"font", &"Label")):
				label.text = "%s %s" % [WING, label.text]
		if o.reward > 0:
			label.text += ", pays %s" % BalanceLabel.credits(o.reward)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	into.add_child(label)


## Whether [param text] shows as more than an empty box in [param font]: an emoji comes from the player's own
## system, and an older one doesn't have them all.
static func can_draw(text: String, font: Font) -> bool:
	var line := TextLine.new()
	line.add_string(text, font, 16)
	var glyphs := TextServerManager.get_primary_interface().shaped_text_get_glyphs(line.get_rid())
	return not glyphs.is_empty() and glyphs.all(func(g: Dictionary) -> bool: return g.font_rid.is_valid() and g.index != 0)


## The minutes a wing mission still takes, rounded up, or -1. In whole ones, as the panel is built anew when
## it changes.
func _minutes_left(o: Objective) -> int:
	var seconds := WingMissions.seconds_left(o)
	return ceili(seconds / 60.0) if seconds >= 0 else -1


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
