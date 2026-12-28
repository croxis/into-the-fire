# Help for new players

A panel at the bottom right shows the controls that are useful at the moment, by the player's own bindings
(issue #99). It is drawn by the client only (`HudLayer`), the same in a cockpit and at a capital ship's helm.

| Moment | What it shows |
| --- | --- |
| Aboard a carrier, at no console | Take the ReadyRoom |
| In the ready room | Click Launch |
| Flying | Turn, thrust, autobreak, next target |
| A hostile is targeted | Fire, next target, aim at a part of it |
| A ship or station that takes yours is targeted | Comms: request docking |
| A jump gate is targeted | Comms: request jump |
| In hyperspace | Turn, thrust, and what to watch for there |

- **Device**: it names keys, or a controller's buttons, for whichever was used last. Moving the mouse or a
  stick lying slightly off its middle doesn't count. A rebind shows at once. Where a controller has no button for
  something, the key is shown.
- **Going away**: a control goes once it has been used three times (uses within 8 seconds count as one). "Go
  flying" goes after three launches, the hyperspace advice after one trip.
- **Show Help**, in the main menu's options, turns it all off. Turning it on again starts over. Both are kept on the
  player's computer (`user://player_config.cfg`, section `help`), not in the world.

Code, in `ui/hud/`: `HelpTopics` (what to show when: add a control or moment there), `InputHints` (bindings in
words), `HelpProgress` (the option and the counts), `HelpPanel` (drawing). Test players (`--launch`, `--gun`) don't
use up the player's help.
