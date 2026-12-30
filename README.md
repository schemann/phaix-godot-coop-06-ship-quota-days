# Ship, Quota, Days

Project files for tutorial 06 of the Godot Co-op series by Phaix on YouTube (https://www.youtube.com/@Phaix).

The run of a co-op game in Godot 4: a ship that stays, a terminal that sells scrap once, days with a clock and a new facility, a quota over three days, game over and a new run. The host keeps all of it as one state for up to six players.

## Steps

Every step of the video is its own folder in `steps/`, the exact state at the end of that
part. Open the project in Godot 4.8, then open `steps/<step>/main.tscn` and press F6 to run
that step. The project's main scene is the final step.

| Folder | Part of the video |
|---|---|
| `steps/step_00_start` | Starting point (the final state of the previous tutorial) |
| `steps/step_01_the_ship` | Step 1 - The ship |
| `steps/step_02_sell_it` | Step 2 - Sell it |
| `steps/step_03_one_state_on_the_host` | Step 3 - One state on the host |
| `steps/step_04_the_day_ends` | Step 4 - The day ends |
| `steps/step_05_the_quota` | Step 5 - The quota |

## Controls

- To play with several windows: Debug, Customize Run Instances, Enable Multiple Instances, set the count (2 to 7), OK, then press F5.
- Type a name, then press Host in one window and Join in the others. The address field holds the host's IP address, and 127.0.0.1 is this computer.
- Tick Bad connection before Join, and that client plays through a lag: every packet waits at least 0.15 s each way, and one in 20 is lost. The numbers are exported in lag.gd.
- In the lobby, a joined game presses Ready. Start is in the host's window only. A player can also join while a run is on.
- E takes the piece of scrap you look at, and at the terminal in the ship it sells the scrap that lies on board (from step 2 on). G drops the piece in the hand, and the mouse wheel changes the slot. On a gamepad: X, B and the two shoulder buttons.
- W A S D or the arrow keys walk, and so does the left stick of a gamepad.
- Click into the window to capture the mouse, then the mouse or the right stick looks around. Esc frees the mouse.
- The ship comes in `step_01_the_ship`, the terminal that can pay twice in `step_02_sell_it`, the money as one value on the host in `step_03_one_state_on_the_host`, the clock and the new facility of every day in `step_04_the_day_ends`, and the quota with the New run button in `step_05_the_quota`.

## Tests

```sh
godot --headless --path . -s res://tests/run_tests.gd
```

## Support

Support the channel: https://ko-fi.com/phaix or https://github.com/sponsors/schemann

## License

Code and scenes: MIT (see LICENSE).
The scrap: Furniture Kit (https://kenney.nl/assets/furniture-kit), Factory Kit (https://kenney.nl/assets/factory-kit), Car Kit (https://kenney.nl/assets/car-kit) and Food Kit (https://kenney.nl/assets/food-kit) by Kenney (www.kenney.nl), CC0, see the License.txt in each folder of scrap/. The body of the toaster is painted red here (one material colour in toaster.glb). The pictures in scrap/icons/ are renders of these models.
The sounds: RPG Audio by Kenney (www.kenney.nl, https://kenney.nl/assets/rpg-audio), CC0, see scrap/sounds/License.txt. The bell of the terminal: Impact Sounds by Kenney (www.kenney.nl, https://kenney.nl/assets/impact-sounds), CC0, see scrap/sounds/CREDITS-impact-sounds.md.
The figure and its skins: Animated Characters Protagonists 1.2 by Kenney (www.kenney.nl, https://kenney.nl/assets/animated-characters-protagonists), CC0, see character/License.txt.
