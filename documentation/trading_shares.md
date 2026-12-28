# Who paid for cargo, and who shares the profit

Built for GitLab #97; owner's decisions 2026-12-27 (#98) and 2026-12-28. Code: `CargoLot`, `CargoPayers`,
`CargoHold` (`economy/`), the money in `Economy` (`set_trade_terms` and what follows it), the sale in
`Market._sell_lots`.

## The rules

**Whoever pays for cargo gets the money when it's sold**, whichever ship carries it and whoever sells it.

| Paid with | The sale goes to | Then, of the profit |
| --- | --- | --- |
| A player's own money | that player | their faction takes 10% |
| A faction's money | that faction | the player who sells it gets 25% |
| A station's fund (NPC runs) | that fund | a player of its side who sells it gets 25% |

- Profit is the sale, with any contract reward, less what those units cost. On a loss nothing is shared.
- Several purchases of one good by one payer have one average price.
- Each press of Sell is one sale, with one profit. Fractions of a credit are carried to the next sale. Payers in one
  sale are worked out apart.
- You can sell your own cargo, or your faction's (its own and its stations'), never another player's. "Pay from" on
  the trade screen picks which, for buying and selling.
- The trade screen says who paid for the selected good, what it cost, and what a sale would bring after the share or
  the cut, contract rewards included (`SaleQuote`, from the same rules; how to open it: `trading_screen.md`).
- Example: bought for 900, sold for 1,000. Own money: 990 for the player, 10 for the faction. Faction money: 975 for the
  faction, 25 for the seller.

## The limit on faction money

A member may have 5,000 credits of their faction's money in cargo at once in the Sandbox and Testbox, for Babylon 5 and
Interplanetary Expeditions (`ScenarioFaction.cargo_limit`; 0, the default: only the leader buys cargo with it). What they
bought counts until somebody sells it. Lost or looted cargo stops counting when the next hour's budget period starts
(`CargoPayers.tied_up` counts what still exists). The hourly allowance and the approval limit are for other purchases,
such as ships; the rank that may spend applies to both.

Share, cut and limit are kept per faction and saved. The scenario sets them once, for old saves too. A leader
changes the share and the limit in play (#102): `faction_leaders.md`.

## When cargo changes hands

- **Dumped**: it keeps its payer and cost. Picked up by whoever paid, or a member of the faction that did, it is as it
  was. For anyone else it is loot: theirs, at no cost, so all of its price is profit.
- **Another player takes a faction's ship**: cargo that is neither theirs to sell nor the ship owner's is bought by the
  station, and its payer is paid (the 10% share applies; nobody gets the 25%). What the station won't buy becomes the ship
  owner's, at its old cost. A private ship's cargo stays as it is.
- **An NPC takes it**: the same, but only the ship owner's cargo stays, since its run sells nothing else.
- **Buying a ship from a station**: as for an NPC; what the station can neither buy nor store goes to the buyer.
- **Selling a ship**: the station buys all its cargo too, or refuses the ship and says which cargo is in the way.
- **Supplies used up** (life support, repairs, production) come from the owner's own cargo first.
- **NPC runs** trade only what their station or company paid for, and nobody takes a share or a cut.
- A capital ship's new helmsman does not clear its hold: the cargo stays its payer's.

Known gap: a player's faction is known only through their character, so cargo the station buys while they are between
lives pays them in full, with no share and no contract reward.

## Cargo from before, and stock

Units in no lot are the ship owner's, at the good's normal price: all cargo in saves older than format 19, a station's
stock, and supplies. `CargoHold.add` and `remove` are for those; anything bought, sold or found goes through `put`
and `take`.
