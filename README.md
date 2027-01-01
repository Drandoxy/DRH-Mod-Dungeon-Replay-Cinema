# Dungeon Replay Cinema

<!-- drh:show -->
Watch your dungeons again. Every run is recorded in a small file (no video) and played back in the game itself.

- The round play button in town, under the options, lists your replays: play or delete them, or select several and delete them at once. When more than one mod has a button, they share one MODS button that lists them.
- A replay plays with a bar as under a video: jump to any moment, pause (also with Space), ten seconds back or on, speed, start over. Escape asks whether to leave.
- Players: pick whom to follow, and add friend, block or report them.
- Following a player shows only the time they were in the dungeon.
- The tutorial's two films are left out of its replay.
- Works with Party DPS Meter, which shows the damage at the moment you watch.
- Your fights in the Training Floor mod's room are recorded too, in a tab of their own. **Record training** in MODS turns that off.

A replay only plays in the game version it was recorded in. The newest 50 replays of dungeons and of training are kept; **Replays to keep** in MODS changes that, up to all of them.
<!-- /drh:show -->

## Preview

The replays button in town:

![Replays button](docs/images/town-button.png)

Your replays, newest first:

![Replay list](docs/images/replay-list.png)

Watching a replay:

![Playback](docs/images/playback.jpg)

The players of the run:

![Players](docs/images/players.jpg)

## For other mods

A replay runs the game's own dungeon. These events on `facade.eventManager` (a `DataEvent` with a String) tell a mod about it:

- `DUNGEON_REPLAY_CINEMA_STATE`: `start` before a replay opens, `end` once its dungeon has closed.
- `DUNGEON_REPLAY_CINEMA_DAMAGE`: the party's damage at the moment shown, `account:total:stretches;...`, a few times a second.

## Credits

The start over icon is [Lucide](https://lucide.dev)'s "repeat", with its license in `Resources/lucide-LICENSE.txt`.
