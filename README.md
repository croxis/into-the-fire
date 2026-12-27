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
| `--max-rewind=MS` | `250` | How far back, in ms, shots are checked against what the shooter saw (0 to 1000). Lower suits PvP. |

Flags take their value after `=`, so `--port 3000` does not work. Unknown flags are logged at
startup and ignored. The full list, including test-only flags, is in
[documentation/command_line.md](documentation/command_line.md).

The release package has ready-made launch scripts in `server/` for PvE, PvP and Sandbox
(`run_pve.sh` / `run_pve.bat` and so on), plus `itf-server.service` to run one under systemd on Linux.
Edit the settings at the top of a script, then run it next to the game.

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
| Esc | Show or hide the menu |

### Gamepad
| Input | Action |
| --- | --- |
| Left stick | Pitch and yaw |
| Right stick left / right | Thrust |
| Right trigger | Roll |
| D-pad | Slide up, down, left, right |
| A (bottom face button) | Fire primary weapons |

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
