class_name WingOrders
extends RefCounted
## What a player can do about a wing just now, for the wing menu (WingMenu) and the controllers'
## wheel (RadialMenu), so both have the same things in the same places (#114). A place in the list is the
## number key, and on the wheel the direction, clockwise from the top.
##
## `who` is the pilot ID an order is for, or 0 for the whole wing.

## In the order of documentation/wing_leaders.md. `order`: LedWings.Order; -1: not built yet (slice 6).
const ORDERS: Array[Dictionary] = [
	{"text": "Form up on me", "order": LedWings.Order.FORM_UP},
	{"text": "Attack my target", "order": -1},
	{"text": "Engage at will", "order": -1},
	{"text": "Cover my target", "order": -1},
	{"text": "Hold here", "order": -1},
	{"text": "Return to base", "order": LedWings.Order.RETURN_TO_BASE},
]
## An order somebody has, in the list on the HUD.
const SHORT := {LedWings.Order.FORM_UP: "Form up", LedWings.Order.RETURN_TO_BASE: "Return to base"}

## What the menu is about. One that is open closes when it changes: its places mean something else then.
enum Kind { NO_WING, MEMBER, LEADER }


static func kind_of(roster: WingRoster) -> Kind:
	if not roster.in_wing:
		return Kind.NO_WING
	return Kind.LEADER if roster.leading else Kind.MEMBER


## [{text, action, order}], action "" for what can't be done.
static func options_for(roster: WingRoster, who := 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match kind_of(roster):
		Kind.NO_WING:
			var text := "Your side lends no wings"
			if roster.pilots:
				text = "Summon a wing (up to %d)" % roster.pilots
			elif roster.needs:
				text = "Summon a wing: needs %s" % roster.needs
			out.append({"text": text, "action": "wing_summon" if roster.pilots else ""})
		Kind.MEMBER:
			out.append({"text": "Leave the wing", "action": "wing_leave"})
		Kind.LEADER:
			for o in ORDERS:
				var can: bool = o.order >= 0 and not is_gone(roster, who)
				out.append({"text": o.text, "action": "wing_order" if can else "", "order": o.order})
	return out


## Whether [param who] was picked and has left the wing since. The orders are off then: one meant for
## them must not go to everybody.
static func is_gone(roster: WingRoster, who: int) -> bool:
	return who != 0 and roster.place_of(who) < 0


## Whom an order is for after [param who]: the whole wing, then each in turn, and round again.
static func next_who(roster: WingRoster, who: int) -> int:
	var next := roster.place_of(who) + 1 if who else 0
	if not roster.leading or is_gone(roster, who) or next >= roster.members.size():
		return 0
	return roster.members[next][0]


static func title_of(roster: WingRoster, who: int) -> String:
	match kind_of(roster):
		Kind.NO_WING:
			return "Wing"
		Kind.MEMBER:
			return "%s's wing" % roster.leader[1]
	if is_gone(roster, who):
		return "No longer in your wing"
	var place := roster.place_of(who)
	return "Wing: %d %s" % [place + 1, roster.members[place][1]] if place >= 0 \
			else "Wing: everyone (%d)" % roster.members.size()


## Asks the server for [param option] (one of options_for). It checks all of it again, and answers on the HUD.
static func send(galaxy: Galaxy, option: Dictionary, who: int) -> void:
	match option.action:
		"wing_summon":
			galaxy.led_wings.request_summon.rpc_id(1)
		"wing_leave":
			galaxy.led_wings.request_leave.rpc_id(1)
		"wing_order":
			galaxy.led_wings.request_order.rpc_id(1, option.order, who)
