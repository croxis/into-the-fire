# The trade screen

Built for GitLab #96; owner's decisions 2026-12-27 (#98) and 2026-12-28. Code: `ui/hud/trade_screen.gd` (`TradeScreen`,
in `HudLayer`), `ship_systems/workstations/trade_console.gd` (`TradeCapability`), `economy/sale_quote.gd` (`SaleQuote`).

## Opening it

It never opens by itself.

| Where | How | Trades for |
| --- | --- | --- |
| Aboard a station with a market, or the Raider carrier | Take the Trade console, in the list or with the trade key | A ship kept in the hangars there that the player may use ("Ship" picks it) |
| At the helm of a ship docked at a market (a medium freighter, the Hyperion) | The Trade button, or the trade key | That ship's own hold |

- The **trade key** is M, or B on a gamepad, and can be rebound (action `trade`). It also closes the screen. Aboard, it
  goes to the console only from the ready room, another console for anybody, or none: never from a helm or a turret.
- Closing it at the console leads back to the ready room, to launch what was loaded.
- Small craft that dock are stored and their pilot comes aboard, so they use the console.

## What it shows

On the left each good, its price and how many are aboard. On the right the selected one: stock, what the station still
buys, who paid for what is aboard, an amount, Buy, Sell, and what a sale would bring (`trading_shares.md`).

- The amount starts at all that can be sold of a good that is aboard, else 1. The next and previous target keys change it
  by ten while the screen is open; Max buy is as many as are in stock, fit and can be paid for.
- "Pay from" picks whose money buys, and whose cargo is sold.
- When Buy or Sell can't be pressed, a line says why.
- On a controller: D-pad or left stick to move, A to press. The line at the bottom names the player's own bindings.

## Rules for changing it

- The server decides. The screen shows what it was sent (`Market.offers`, `Purse`) and only asks (`Market.request_trade`),
  with the total it showed, so a price that moved is refused. Sitting at the console isn't required by the server, as
  before #96: being aboard with a ship they may use is.
- What the cargo cost comes in `Purse.lots`. An older server doesn't send it: then there is no sale preview.
- Whatever gets a `Market` needs a Trade console (`console_trade.tscn`) under `Consoles`; `test_trade_console.gd` lists them.
