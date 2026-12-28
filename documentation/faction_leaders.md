# Leading a faction

Built for GitLab #102; owner's decisions 2026-12-27 (#98) and 2026-12-28. Code: `FactionLeaders`, `LeaderCommands`
(`factions/`), `LeaderPanel` (`ui/hud/`), `Purse.request_terms` (`economy/`), `DiscordAdmin` (`boot/`).

## Appointing a leader

Only the host can. In the host's own game, open the console (the ` key):

```
faction_leader "Interplanetary Expeditions" Anna
faction_leader "Interplanetary Expeditions"
```

The second shows who leads. Names with spaces need quotes; case doesn't matter unless two names differ only by case.
A dedicated server has no console: its Discord bot's admins (`discord_admins`) use `/faction_leader` with the same two
values. `README.md` has the setup.

- The player must have joined this world before, and may be offline.
- If their character is in another faction, they are refused. Between lives they have no faction, so they can be
  appointed, and lead once they start there.
- The host may appoint their own player. A joined player can't appoint anyone: no network request does it.
- There is no command to leave a post empty; appoint somebody else.

## Who leads

- `Faction.leader_player_id` is a player ID, so it survives death, logging out and saves (format 20; written with each
  save, not journalled). Always ask `Faction.led_by(character)`.
- `Faction.leader_id` is the scenario's NPC leader (General Harlan, for Earthforce in the Sandbox). A player leader
  stands in for them.
- A leader who starts in another faction leaves the post. It goes to the NPC leader if alive, else to the
  highest-ranked player online there (a tie: the longest service). With nobody online it waits
  (`Faction.SUCCESSOR_WANTED`), and the first of its players to log in leads.
- A faction that never had a player leader doesn't get one by itself.
- The faction's own players are told when somebody new leads. No other side's client learns who does: it could name a
  player behind a cover (`Transponder`).

## What a leader can do

Aboard a station or capital ship, the panel under Access has two sliders. A change applies when the slider is let go,
and the faction's players who are online are told.

| Setting | Range | What it does |
| --- | --- | --- |
| Share of members' profit | 0 to 50% | Taken from trades with their own money (`trading_shares.md`) |
| Faction money per member in cargo | 0 to 50,000 cr | 0: only the leader buys cargo with it |

The seller's 25% cut isn't the leader's to change. The server takes the sender from the connection, checks they lead,
and keeps both values in range.

A leader also spends the faction's treasury with no limit or approval (`Economy.may_spend`), and may name the captain of
its ships (`ShipCaptain`). Approving members' spends and reading the audit have no screen yet.
