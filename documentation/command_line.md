# Command-line flags

The game reads its run mode from the command line. `boot/launch_options.gd` (`LaunchOptions`) parses
the flags, and `entry.gd` starts the matching mode. What a test player does by itself (`--launch`, `--gun`
and the flags that add to them) is in `boot/test_player_run.gd` (`TestPlayerRun`). Parsing uses no nodes, so
`tests/unit/test_launch_options.gd` can test it.

In the examples, `$GODOT` is the custom engine binary (see [testing.md](testing.md)). When running from
source, put the game's flags after `--path .`. An exported build takes the same flags directly:
`./itf.x86_64 --server`.

```bash
$GODOT --path . --testserver
```

## Run modes

Give at most one mode flag. If you give more than one, the first one in this table wins.

| Flag | Mode |
| --- | --- |
| (none) | **Client**: title screen and main menu. Single player and host-and-play start here. |
| `--server` | **Dedicated server**: no local player and no UI. |
| `--testserver` | **Test server**: hosts a game called "Test Server" and plays in it (developer shortcut). It starts Testbox (`b5:testbox`) unless `--scenario` says otherwise. |
| `--testplayer` | **Test player**: waits 5 s, then joins a server as "Test Player" (developer shortcut). |

A process also runs as a dedicated server, with no mode flag, when:

- it is an export with the `dedicated_server` feature, or
- the display server is headless (`--headless`), because a menu can't be shown without a screen.

`--headless --testserver` stays a test server; the smoke test and two-process tests rely on that.

The soundtrack (`music/music_player.gd`) plays for a player with a screen, starting once they are in a world. Any test flag (`--testserver`, `--testplayer`, or the automation flags such as `--launch`, `--fire`, `--faction`) turns it off, so test runs stay quiet.

## Options

| Flag | Used by | Default | Meaning |
| --- | --- | --- | --- |
| `--port=N` | all network modes | `2258` | Port to host on or join. Must be from 1 to 65535; any other value is ignored and logged. |
| `--max-rewind=MS` | hosting (`--server`, `--testserver`, the menu) | `250` | How far back, in milliseconds, players' shots are checked against where they saw their target (favour the shooter). 0 to 1000; any other value is ignored and logged. Lower suits PvP. |
| `--game=NAME` | `--server` | `default` | Name of the hosted game. |
| `--password=PW` | `--server` | (empty) | Password clients must give to join. |
| `--pause-when-empty=on\|off` | `--server` | `on` (`off` with any test flag) | The world stands still while no player is connected, and goes on from the same moment when one joins (`world/empty_pause.gd`). Use `off` to watch NPCs or waves run by themselves. A game someone hosts and plays in never pauses. |
| `--quiet-ticks=N` | hosting | `4` | Star systems with no player in them take one long step every N ticks (1 to 6) instead of one every tick. Nobody can see them, and it saves a lot of CPU. `1` runs every system every tick. |
| `--merit-rate=X` | hosting | `1` | Multiplies all merit players earn toward promotion (`wing_leaders.md`): 0 (none) to 100, fractions allowed; any other value is ignored and logged. |
| `--save-dir=DIR` | any server, the main menu | `user://saves` for `--server` and the menu; none for the test modes | The folder of world saves, one SQLite database per world (`saves/`). A dedicated server continues the world saved there on boot, or starts a new one and saves it there. PvE and PvP are never saved (`Scenario.saved`). The main menu lists and continues the worlds there (Load Game), and saves new ones there (New Game). Only one process can run a world: a second is refused while the first runs (`saves/save_lock.gd`; the empty `NAME.sqlite.lock` beside a save can stay). `--testserver` saves only when given this. |
| `--no-save` | any server, the main menu | off | Save nothing, whatever `--save-dir` and `--world` say: every world starts new and is gone when the game quits, and no saved world is played or written. For playtests that aren't about saves. In the menu, New Game makes unsaved worlds and Load Game's Continue is refused (it still lists saves, and Delete works). `--testserver` without `--save-dir` saves nothing anyway. |
| `--world=NAME` | with saves (`--server`, `--testserver`) | `default` | The world's save, `NAME.sqlite` in the save dir: continued if it is there, else a new world is started from `--scenario` and saved under this name. Letters, digits, `_` and `-`; any other name is ignored (logged) and `default` is used. Players see `--game`, not this. The main menu doesn't use it: it names a new world after its game ("My World" is `My_World`), so `--world=My_World` serves that one. |
| `--dump-save=WORLD\|PATH` | on its own, with `--headless` | (empty) | Print a world's save as text and quit (`saves/save_dump.gd`): its format, then every table and row, with players' salts and hashes hidden. A name is a world in the save dir (`--save-dir`, else `user://saves`); a value with a `/` or ending `.sqlite` is a file. Exit code 1 when there is no such save. Never migrates it or changes its rows (opening it does switch a file to WAL mode, as the game does). Works on a world a server is running too: it prints what is saved so far. For debugging. |
| `--autosave=MINUTES` | with saves | `10` | How often the running world is saved, in the background; `0` for never. It is also saved on a clean shutdown (`--quit-after`, a quit); SIGTERM and SIGINT quit cleanly and save too, with the 4.8-itf.7 engine (godot-custom patch 0003); a second signal or SIGKILL keeps only the last autosave. |
| `--ledger-days=N` | with saves | `0` | How many real days of money transfers, and of factions' spending audits, the save keeps (whole days, up to 36500). At each save, older transfers are folded into one summary row per account (`transfer_checkpoints`: balance, total in, total out, count) and older audit rows are deleted. Balances never change. `0` keeps everything. Archived rows can't be brought back. |
| `--absent-players=MODE` | with saves | `dock` | After a restart (crash or clean), player characters come back from the journal where they were, away until their players log in. One whose player hasn't come back after `--absent-grace` is moved aboard the nearest carrier on their side in their system (`dock`, their craft goes) or flown there by the AI (`ai`). Already aboard a carrier: they stay. |
| `--absent-grace=MINUTES` | with saves | `5` | How long those characters wait for their players first, in game time: a world paused while empty waits too. |
| `--discord-token-file=PATH` | `--server` | (empty) | File holding the Discord bot token. Setting it turns the bot on (`wants_discord_bot`). The token is never a flag, so it stays out of the process list. Keep the file readable by the server only. |
| `--discord-guild=ID` | `--server` | (empty) | The Discord server (guild) the bot works in, by its numeric ID. Digits only; anything else is ignored and logged. |
| `--discord-admins=ID,ID` | `--server` | (empty) | Discord user IDs allowed to run admin commands, comma-separated, digits only. They may use `/faction_leader` (`faction_leaders.md`); `/status` is open to everyone in the server. |
| `--discord-webhook-file=PATH` | `--server` | (empty) | File holding a channel webhook URL that game events are posted to. Optional, and it works without the bot. Treat the URL as a secret. It posts a start message with the `/status` block, then a message when a player joins (first time, or "is back"), when a player leaves, and when the world pauses for lack of players. Player names never ping anyone. |
| `--public-address=ADDRESS` | `--server` | (empty) | The address players connect to, a domain or IP with the port. Shown by `/status` and the start message. Not the password. |
| `--config=PATH` | `--server` | `server.cfg` beside the game (see above) | The settings file a dedicated server reads. |
| `--log-detail[=LIST]` | any mode | off | Log routine detail too, which is hidden otherwise. A comma-separated list of categories, or all of them with no list: `crew` (each character appearing and sitting down), `ships` (the steps of adding and launching a ship) and `network` (traffic reports while nobody is connected). An unknown category is ignored and logged. Warnings and errors always show. New lines: `Log.detail` (`logger.gd`). |
| `--host=ADDR` | `--testplayer` | `127.0.0.1` | Server to join, as an IP or hostname. Set this when the test player runs on another device. |
| `--scenario=ID` | `--server`, `--testserver` | `b5:sandbox` (`--testserver`: `b5:testbox`) | The scenario a new world starts from, by content ID (`documentation/scenarios.md`), e.g. `--scenario=b5:pvp`. |
| `--faction=NAME` | `--testplayer`, `--testserver` | (empty) | Spawn in this faction (its `name` in the scenario, e.g. `--faction="Babylon 5"` in the Sandbox, in Testbox and in PvE) as soon as the server's factions arrive (the test server: once its world is built), instead of waiting in the join menu. Used by automated two-process tests. |
| `--name=NAME` | `--testplayer` | `Test Player` | The name to log in as. Two test players at once need two names: the server refuses a second login by one name. |
| `--wing=NAME` | `--testplayer` or `--testserver` with `--faction` | (empty) | Join this wing of the spawn ship's air group (e.g. `--wing="Beta Wing"` in PvE, PvP or Testbox), where the scenario lets players pick (`players_pick_wing`); the server refuses a wing that ship doesn't have. Empty, or where players don't pick: the smallest wing. |
| `--spawn-at=NAME` | `--testplayer` or `--testserver` with `--faction` | (empty) | Spawn aboard this spawn point (a ship with launch bays, e.g. `--spawn-at="EASS Hyperion"`) instead of the first one offered. Every star system is searched, in the scenario's order; if two systems offer a spawn point of that name, the first system's wins. |
| `--launch` | `--testplayer` with `--faction` | off | Once aboard, press Launch by itself, as a player would. Used by automated two-process tests of a remote pilot flying. |
| `--fire` | `--testplayer` with `--launch` | off | Once flying (3 s after launch), hold the trigger. Used by automated lag runs of weapons. |
| `--fly` | `--testplayer` with `--launch` | off | Once flying (3 s after launch), thrust and turn in a fixed pattern that changes every 2 s. Used by lag runs of own-ship prediction while steering. |
| `--fly-out` | `--testplayer` with `--launch` | off | Once flying (3 s after launch), full thrust straight ahead, never turning (`--fly` wins if both are given). Used to cross the edge of Babylon 5's 300 km frame (`tests/lag/frame_run.sh 50 240 --fly-out`). |
| `--frame-log` | any network mode | off | Print other ships' and their shots' offsets from Babylon 5: the server's each tick, a client's as drawn (`FrameProbe`, lines starting `FRAMELOG`). Read by `tests/lag/frame_compare.py`; see [testing.md](testing.md). Debugging only: a lot of output. |
| `--gun` | `--testplayer` with `--faction` | off | Once aboard, take the first turret console (`Consoles/Turret1`, e.g. with `--spawn-at="EASS Hyperion"`) and traverse it, reversing every 2 s; with `--fire`, hold the trigger. Used by lag runs of turret prediction. |
| `--trade` | `--testplayer` with `--launch` | off | Before launching, buy one unit of the market's smallest good into the last stored ship the ready room lists (a trade from a hangar, #49) and log the answer. Used by the join smoke. |
| `--dock` | `--testplayer` with `--launch` | off | 5 s after launching, ask the carrier it launched from to dock (as the comms menu's Request docking) and log each docking status the server sends. |
| `--jump` | `--testplayer` with `--launch` | off | 3 s after launching, fly to the nearest jump gate (`JumpRunPilot`: round any station on its axis, slow to 300 m/s on the axis), ask it to open at 3.5 km, cross the vortex mouth, log whether it arrives in hyperspace riding out of the exit, then cross to the next beacon at the 1.5 km/s limit (about 3.5 minutes) and out through its gate. Used by lag runs of a pilot jumping (`tests/lag/lag_run.sh 50 0 0 300 --jump`, Sandbox at Ran). |

Flags take their value after `=`. A space-separated value (`--port 3000`) is not read: `3000` is
reported as an unknown argument. Unknown arguments are logged at startup ("Ignored arguments") and
otherwise ignored.

## Server settings file

A dedicated server (`--server`, or `--headless` with no mode flag) starts with the settings in `server.cfg`, and
any flag on the command line overrides it. The file is a Godot `ConfigFile`: one `[server]` section, keys named
as the flags with `_` for `-` (`port = 2258` is `--port=2258`), and `;` for comments (`#` is not a comment in this
format). `boot/server_config.gd` (`ServerConfig`) reads it; the keys are listed there.

- **Where:** next to the exported game's executable (`itf.x86_64` in the same folder as `server.cfg`), or in the
  project folder when running from the editor or from source. `--config=PATH` names another file.
- **Created:** the first time a dedicated server starts with no file there, with the defaults written out. An
  existing file is never overwritten, and a file that cannot be written leaves the defaults in force.
- **Problems** (an unknown key or section, a list where one value goes) are logged as warnings and the rest of
  the file is used.
- `--testserver`, the test player and `--dump-save` do not read it.
- Discord keys (`discord_token_file`, `discord_guild`, `discord_admins`, `discord_webhook_file`) mirror the `--discord-*` flags above. Secrets go in files, never in the file itself.
- `public_address` mirrors `--public-address`. It is not secret: `/status` shows it to anyone in the server.
- The file can hold a `password`: keep it readable by the server only, and never in the repository (`/server.cfg`
  is git-ignored).

## Engine flags

These belong to Godot, not to the game, but matter here:

| Flag | Notes |
| --- | --- |
| `--headless` | No window and no GPU. Required for dedicated servers on machines without a GPU; nothing on the server path may depend on rendering. With no mode flag it means dedicated server. |
| `--xr-mode on` | Starts OpenXR. OpenXR can only start with the engine, so the project keeps `xr/openxr/enabled` off and needs this flag. Players can also switch with Options > "VR mode", which restarts the game with or without it (`LaunchOptions.restart_args`). XR is low priority for now. |

`--xr_mode` (underscore) is the game's own flag and only prints a hint to use `--xr-mode on`.

## Common setups

Dedicated server with a password:

```bash
$GODOT --headless --path . --server --game=Epsilon --password=secret --port=3000
```

Dedicated server for a world of its own: the first start makes `epsilon.sqlite`, later ones continue it. Don't
serve a world that another running game or server has open.

```bash
$GODOT --headless --path . --server --game=Epsilon --world=epsilon --scenario=b5:sandbox
```

Host-and-play plus a second player on the same machine:

```bash
$GODOT --path . --testserver
```

```bash
$GODOT --path . --testplayer
```

A test player on another device, such as a Steam Deck, joining a `--testserver` on the dev machine.
Use the dev machine's LAN IP, and let UDP port 2258 through its firewall (ENet uses UDP):

```bash
./itf.x86_64 --testplayer --host=192.168.1.50
```

Two-process automated test, with the test player spawning straight into a faction:

```bash
$GODOT --headless --path . --testserver
```

```bash
$GODOT --headless --path . --testplayer --faction="Babylon 5" --wing="Zeta Wing"
```
