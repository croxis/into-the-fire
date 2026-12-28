class_name SaleQuote
extends RefCounted
## What selling cargo would bring, for the trade screen to show before the player sells (#96).
## Worked out on their client from what the server told it: the market's prices, and what their
## cargo cost (Purse.lots). The sale itself is the server's (Market._sell_lots), by the same
## rules; hundredths of a credit carried from sale to sale can make a share or cut a credit more.


## Selling [param count] units of [param good_id] to [param market] from [param lots]
## ([units, paid, payer, payer_id] each, in the order they go): {"sale", "reward" (goods
## contracts), "paid", "profit", "taken" (their faction's [param share] percent of it), "get"}.
## [param for_faction]: it is their faction's cargo, and what they get is [param cut] percent.
## [param reward_for]: func(count) -> what contracts pay for the first count units.
## {} when the lots don't cover the count: an older server doesn't send them.
static func of(market: Market, good_id: StringName, count: int, lots: Array, for_faction: bool, share: int,
		cut: int, reward_for: Callable) -> Dictionary:
	var sales: Array[CargoLot] = []  # One per payer, as Market._sell_lots.
	var left := count
	for row: Array in lots:
		if left < 1:
			break
		var from := CargoLot.of(row[2], row[3]).with(good_id, row[0], row[1])
		var part := from.split(left)
		left -= part.units
		var same := sales.filter(func(s: CargoLot) -> bool: return s.paid_by(part))
		if same.is_empty():
			sales.append(part)
		else:
			same[0].units += part.units
			same[0].paid += part.paid
	if count < 1 or left > 0:
		return {}
	var out := {"sale": 0, "reward": 0, "paid": 0, "profit": 0, "taken": 0, "get": 0}
	var sold := 0
	for sale in sales:
		var price := market.quote_sell(good_id, sold + sale.units) - market.quote_sell(good_id, sold)
		var reward: int = reward_for.call(sold + sale.units) - reward_for.call(sold)
		sold += sale.units
		var profit := price + reward - sale.paid
		out.sale += price
		out.reward += reward
		out.paid += sale.paid
		out.profit += profit
		if not for_faction:
			var taken := _percent(profit, share)
			out.taken += taken
			out.get += price + reward - taken
		elif sale.payer != CargoLot.Payer.STATION or sale.payer_id != market.object.ship_id:
			out.get += _percent(profit, cut)  # A station's own goods brought back earn nothing.
	return out


@warning_ignore("integer_division")
static func _percent(profit: int, percent: int) -> int:
	return maxi(profit, 0) * percent / 100
