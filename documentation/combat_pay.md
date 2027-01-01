# Pay for fighting and guarding

Decided by the owner on 2026-12-24 (GitLab #76). Two ways to earn credits with a fighter, beside patrol shifts: destroy
hostile ships, and stay with a cargo ship until it docks. Neither needs an order. The server works both out; clients only
get the line on the HUD that says what was paid, by whom and why.

## Who pays

The treasury of your side's **top** faction: the Earth Alliance pays for Earthforce, Babylon 5 and the Jovian Colonies, whose
own are small or empty. It starts at a trillion credits, and the payments are in its statement.

- Short: it pays nothing, and the players are told.
- An empty treasury offers no pay for kills and says nothing at each one: the Raiders' in the Sandbox (until they put money
  in it), everyone's in PvE and PvP.

## Destroying a hostile ship

| Ship | Reward |
| --- | --- |
| Fighter, shuttle | 500 |
| Capital ship or station | 5,000 |

- **Split by damage done** to the hull. A player who did 40% gets 200 of 500 credits, also if they died or left since.
- **NPCs' part** is spent, as their wage: it leaves the treasury and nobody gets it. So is that of an absent player whose
  ship the AI flies.
- **Unpaid parts**: hull the ship still had when it was lost another way (a vortex), and damage by anyone it wasn't hostile
  to. Damage past its last point of hull doesn't count.
- **Disguised ships** (hacked transponder): only hits after the cover is blown count. Shooting what looks like a friendly
  shuttle earns nothing, even if it was a Raider.
- A damaged ship that docks starts afresh: whoever destroys it later is paid by the damage since. A jump changes nothing.
- **No limit** on how often one player's ship pays, so a Raider and a friend can farm it. The owner's answer is not a limit:
  a Raider who keeps losing ships is to lose standing with the Raiders, until they lend them none or throw them out. Not
  built.

## Guarding a cargo ship

50 credits for each whole minute beside it, 20 minutes a trip at most, paid when it docks. Destroyed on the way: nothing.
It may only shelter from a threat there (`npc_cargo_runs.md`): that pays too, and a new trip starts.

- **Which ships**: NPC shuttles of your side on a cargo run (`npc_cargo_runs.md`), out or back. Not players' ships: two
  friends could fly to and fro for the pay.
- **Beside it**: within 5 km (the leash of NPC escorts), flying a small craft, in hyperspace too. Not aboard a capital ship.
- You needn't be there when it docks: the minutes you were count. After the first, the HUD says so.
- Each guard gets the full pay. Beside two shuttles, a minute counts for the nearest.
- A Raider under cover earns nothing: their true side counts.

## Merit

Both also earn merit toward promotion, in Earthforce, Babylon 5 and among the Raiders, even where no money is paid: `wing_leaders.md`.

## Saves

Nothing new is saved. Credits paid are in the ledger. A restart forgets who damaged a ship still flying, and the minutes of
trips under way, as it does patrol shifts.

## Code

`economy/kill_pay.gd` (`KillPay`), `economy/escort_pay.gd` (`EscortPay`, `Galaxy.escort_pay`), `economy/side_pay.gd`
(`SidePay`: treasury and HUD line), `ship_systems/weapons/damage_log.gd` (`DamageLog`, `Ship.damage_log`). A shot is signed
by whoever fired it (`Shot.sign`), so a gunner who dies first is still paid. Tests: `test_kill_pay.gd`, `test_escort_pay.gd`.

## Trying it

With `--testserver --no-save`, `npc_cargo Ganymede Callisto foodstuffs 300` on the host's console (the ` key) sends a shuttle
to guard. The Testbox's Raiders have nobody until `npc_raiders 3 8` brings three fighters at your own ship, 8 km
ahead. For a raid, host the Sandbox with a second player as a Raider.
