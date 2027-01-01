# Xal's Quest Compass

A World of Warcraft addon that keeps every quest you can hand in on one card,
nearest first, and points you to where it goes. For Retail, MoP Classic,
Classic Era and WoW Forever.

## The quest window

- One ready quest at a time, with a large distance readout. Roll the mouse wheel over the card to go through the others; dots underneath show where you are in the list.
- **Navigate** points you to the turn-in. **Track** puts the quest on your objective tracker.
- Hover the card to preview money, XP, items and reward choices. When a quest lets you pick one reward, each choice is listed with what it sells for, and the best one is marked.
- A line under the dots adds up the XP and money your ready quests will give you, and tells you when it is enough to level up.
- **This zone only** switches between your current zone and everywhere.
- **Route All** plans one trip through all your ready quests, moves on as you hand each one in, and lets you skip a stop or cancel.
- A ready daily or weekly quest on Retail warns you when it has under an hour left.
- Click the title to tuck the window away. Hold Shift and drag to move it.

## The zone alert

Whenever the window is closed, a gold owl stays on screen. It is grey with
nothing to hand in, and glows blue with a count when something is ready. The glow
turns gold when handing everything in would level you up. Hover it
for the list and what the ready quests are worth in XP and money, click it to open the window, and drag it or set its position and
size in settings.

## Finding the turn-in

- **TomTom**, if you have it installed and the TomTom setting is on.
- Otherwise the **compass arrow**, if you have Shortest Path Forever: the owl in a ring with an arrow circling it, the yards and the quest name, and your walk drawn on the world map and minimap as a line or dots.
- Otherwise the game's own quest tracking.

Retail shows distances in yards. WoW Forever does too once you have been in a
quest's turn-in zone, because the spot is remembered. On Classic Era and MoP
Classic, quests in your zone show as "nearby".

## Make it yours

- Three styles: Bubble, Stone and Scroll.
- Six skins: Crimson, Ember, Bronze ledger, Midnight, Indigo slate and Parchment (light).
- Font, outline, size, shadow, text color or class color, window scale, and optional ElvUI skinning (experimental).
- Optional auto turn-in, auto accept and a ready sound, all off to start. Hold Shift to pause the automation.
- Fade the window out when nothing is ready.
- Minimap button: left-click for settings, right-click for the quest window.

## Commands

| Command | Effect |
|---|---|
| `/xqc` | Show or hide the quest window |
| `/xqc show` / `/xqc hide` | Show or hide it |
| `/xqc nav` | Navigate to the nearest ready quest |
| `/xqc options` | Open settings |

`/questcompass`, `/qtt` and `/questturnin` work the same as `/xqc`.

## Installation

1. Download the latest release.
2. Extract the `XalsQuestCompass` folder into your game's `Interface/AddOns/` folder (for example `World of Warcraft/_retail_/Interface/AddOns/`).
3. Start the game.

## License

All Rights Reserved -- see [LICENSE.md](LICENSE.md).

The bundled fonts are licensed separately under their own open-source
licenses -- see [LICENSE.md](LICENSE.md) and the license files in `Fonts/`.
