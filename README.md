# Into The Fire
A Godot Babylon 5 game.

## Play instructions
Open and forward port 2258 to have others join your game.

## Dedicated server
Run the game without a window or GPU, for a server that others join:

```bash
./itf.x86_64 --headless --server --game=Epsilon --password=secret --port=3000
```

From source, use `godot --headless --path . --server ...` with the same flags.

| Flag | Default | Meaning |
| --- | --- | --- |
| `--headless` | off | No window and no GPU. Use it on servers without a display. |
| `--server` | off | Run as a dedicated server with no local player or menu. |
| `--port=N` | `2258` | UDP port to host on (1 to 65535). Forward it on your router. |
| `--game=NAME` | `default` | Name of the hosted game, shown to players. |
| `--password=PW` | empty | Password clients must enter to join. Empty means no password. |
| `--pause-when-empty=on\|off` | `on` | The world stands still while no player is connected, and goes on when one joins. |
| `--quiet-ticks=N` | `4` | Star systems with no player in them take one step every N ticks (1 to 6), which saves a lot of CPU. 1 runs every system at the full rate. |
| `--merit-rate=X` | `1` | Multiplies the merit players earn toward promotion: 0 (none) to 100. 2 is twice as fast. |
| `--max-rewind=MS` | `250` | How far back, in ms, shots are checked against what the shooter saw (0 to 1000). Lower suits PvP. |

Flags take their value after `=`, so `--port 3000` does not work. Unknown flags are logged at
startup and ignored. The full list, including test-only flags, is in
[documentation/command_line.md](documentation/command_line.md).

The release package has launch scripts in `server/` (`run_*.sh` and `run_*.bat`) that only start the game as a
headless server, plus `itf-server.service` to run one under systemd on Linux. The settings are in `server.cfg`.

### Setting up a server
1. Get the release package for your platform: the game (`itf.x86_64` or `itf.exe`, with `itf.pck`) and the
   launch scripts in `server/`.
2. Forward the server's UDP port (`2258` by default) on your router to the machine that runs it.
3. Start it from the folder with the game in it:
   - Linux: `./run_sandbox.sh`
   - Windows: `run_sandbox.bat`
4. The first start writes `server.cfg` next to the game, with every setting and its default written out, then stops
   with "server.cfg created. Review settings before running again". Edit the file, then start the server again.
   Flags given on the command line override the file.
   When a later version adds settings, the next start adds them to your file (commented out, with their notes)
   and stops with "New options added to server.cfg. Review them before running again". Your own lines are never changed.
5. Players join with the address your router forwards to: your public IP or a domain, and the port. Set
   `public_address` in `server.cfg` so `/status` in Discord can show it to them (see below).
6. The world is saved as you play, in the save folder (`--save-dir`, default `user://saves`), and the next
   start continues it. Keep the folder when you update the game.

On Linux, run the server as a service that restarts after a crash and starts at boot: follow the steps in the
header of [`server/itf-server.service`](server/itf-server.service).

Anything in the command line or a script can be seen by other users on the machine (`ps`, `systemctl status`), so
keep the password in `server.cfg`, which only the server's user should read.

### Settings file (`server.cfg`)
A minimal file looks like this. Lines starting with `;` are comments:

```ini
[server]
game = "My Galaxy"
port = 2258
password = "a password for your players"
public_address = "game.example.org:2258"
```

Every setting, with its default, is in [documentation/command_line.md](documentation/command_line.md). The
file the server writes on its first start lists them all, commented out.

### Discord bot and webhook
The server can post to a Discord channel and answer commands. The two parts are independent: set up either
one, or both.

- **Webhook** (channel posts, no bot): the server posts a start message with the same block `/status` shows,
  then a message when a player joins (new, or "is back"), when a player leaves, and when the world pauses
  because nobody is connected. Player names never ping anyone.
- **Bot** (the `/status` and `/faction_leader` commands): anyone in the Discord server can run `/status` and see the connect address,
  players online, uptime and world time. The reply is visible only to the person who ran it.

**Keep the secrets out of `server.cfg` and the command line.** Put the bot token and the webhook URL each in its
own file, readable only by the server's user (on Linux: `chmod 600`), and give the file's path in `server.cfg`.

#### Set up the webhook
1. In Discord, open the channel the messages should go to, then **Edit Channel → Integrations → Webhooks →
   New Webhook**. Copy the webhook URL.
2. Save the URL in a file, such as `/etc/itf/discord_webhook`, with nothing else in it.
3. In `server.cfg`, set `discord_webhook_file = "/etc/itf/discord_webhook"`.

Treat the URL as a password: anyone who has it can post to the channel.

#### Set up the bot
1. Go to the [Discord developer portal](https://discord.com/developers/applications) and create an application.
   Under **Bot**, reset the token and copy it. The bot needs no privileged intents, so leave those off.
2. Save the token in a file, such as `/etc/itf/discord_token`, with nothing else in it.
3. Under **OAuth2 → URL Generator**, tick the scopes `bot` and `applications.commands`. Open the URL it makes
   and add the bot to your Discord server. `/status` needs no extra permissions.
4. Get your server's ID: in Discord, turn on **User Settings → Advanced → Developer Mode**, then right-click the
   server and choose **Copy Server ID**.
5. In `server.cfg`, set:
   ```ini
   discord_token_file = "/etc/itf/discord_token"
   discord_guild = "123456789012345678"
   ```
   `discord_guild` is the server ID from step 4. Commands are registered for that server, so `/status` appears at once.
6. Start the server. The log should say `Discord bot: commands registered in guild`. Then type `/status` in the
   Discord server to check it answers.

#### Let admins appoint faction leaders
`/faction_leader` makes a player a faction's leader, who then sets its share of members' trading profit
([documentation/faction_leaders.md](documentation/faction_leaders.md)). Only the users in `discord_admins` can use it;
without that setting, nobody can. With Developer Mode on, right-click a user and choose **Copy User ID**, then set:
```ini
discord_admins = "111111111111111111,222222222222222222"
```

#### If it doesn't work
- `Discord bot: no token in ..., so it is not started`: the token file is missing, empty or in the wrong place.
  The server keeps running without the bot.
- `Discord webhook: no valid URL in ...`: the file does not hold a `https://discord.com/api/webhooks/...` URL.
  The server keeps running without the webhook.
- `Discord bot: could not register commands`: the bot is not in the server, or `discord_guild` is wrong.
- Discord refuses the token, and the bot stops retrying. Reset the token in the developer portal and update the file.

## Controls
### Flight
| Key | Action |
| --- | --- |
| W / S | Pitch down / up |
| A / D | Yaw left / right |
| Q / E | Roll counter-clockwise / clockwise |
| Shift | Thrust forward |
| Ctrl | Thrust backward |
| Left / Right arrow | Slide left / right |
| Up / Down arrow | Slide up / down |
| [ | Toggle auto spin stabilize |
| ] | Toggle auto brake |
| Backslash \ | Debug all stop |
| Space | Fire primary weapons |

### Cameras and menus
| Key | Action |
| --- | --- |
| F5 | Switch between 1st and 3rd person camera |
| F4 | Toggle the RTS camera |
| W A S D (RTS camera) | Move the camera |
| Q / E (RTS camera) | Rotate the camera |
| Mouse wheel or = / - (RTS camera) | Zoom in / out |
| Right mouse drag (RTS camera) | Rotate the camera |
| ` (next to the 1 key) | Open the developer console and toggle performance metrics |
| G | Wing menu: summon a wing, then 1 to 6 for its orders (Lieutenant and up); G again picks one wingman |
| Esc | Show or hide the menu |

### Gamepad
| Input | Action |
| --- | --- |
| Left stick | Pitch and yaw |
| Right stick left / right | Thrust |
| Right trigger | Roll |
| D-pad | Slide up, down, left, right |
| A (bottom face button) | Fire primary weapons |
| Y held, then LB | Wing orders; RB picks one wingman |

## Build instructions
Requires a [custom build of godot](https://gitlab.com/croxis/godot-custom/-/packages/): Doubles, LimboAI, and a patch for better control of the physics engine


## Tutorials that helped me alot
[Make an RTS camera](https://www.youtube.com/watch?v=t-tkFxhpiCs&list=PLUzx1-8efVAoswyWSJh-du7HCCuVL3ckt)

## Use of LLM AI
I've been working on a Babylon 5 game project for almost two decades now. I've 
learned a lot despite having almost no formal programming training. Would
I rather develop this fully with humans? Yes. Yet between parenting, my day job, and getting well into middle age
I've decided to let claude finish this for me.

If you wish I didn't slop this, where was YOUR pull requests?
