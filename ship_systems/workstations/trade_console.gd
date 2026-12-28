class_name TradeCapability
extends ConsoleCapability
## A Trade console (#96), on every station with a market and the Raider carrier: sitting here
## opens the trade screen (TradeScreen, in HudLayer, which a docked ship's helm shares, so the
## console has no HUD of its own). It trades for ships kept in the hangars here. The server
## checks each trade by where the trader is aboard, not by this seat (Market.trade).


func is_public() -> bool:
	return true
