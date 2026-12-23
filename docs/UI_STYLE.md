# The new look of the interface (Dec 23, 2026)

Matt wants the interface to follow TFC2 (The Fertile Crescent 2) very closely in **layout, flow and feel**.
All artwork is **our own**: no picture, icon, frame, font or text of that game is copied, traced or stored in the repo (it is public).
Never save a screenshot of it in the repo, and never aim for "the same picture": same place and job on the screen, our own drawing.

## Our own theme: "carved stone at dawn"
- Panels: warm sandstone blocks (irregular, chipped, bronze pins in the corners) round a dark umber inside (`UITheme.STONE_DARK`).
- Painted band along the top edge of panels: our own repeating motif of rising half suns and rays, in the player's team colour.
- Buttons: baked clay tablets, icon pressed in (dark brown, one light edge). Hover: lighter. On/active: gold-yellow. Off: grey.
- Numbers and stats stand on dark inset fields. Headings: carved capitals (Cinzel) on a small plaque, thin rules to both sides.
- Our emblem is a rising sun over a horizon. Researched things are marked with it. Research points: a clay tablet with wedge marks (res_research).
- Pixel art at one scale: 1 art pixel = 2 screen pixels at 100% UI scale, no smoothing.

## The match screen (1280x720 at 100%; everything keeps its place at 50-250% and at 16:10, 4:3, 21:9)
- **Top centre: one resource bar** hanging from the top edge, about 420-640 wide: people (count/room, villagers and soldiers under it) |
  wood, clay, metal, leather, bricks: icon, number, and small under it how many gather it | **food in the middle in a big round dial** that hangs
  lower than the bar: icon, number, a ring that shows how long the food lasts (green filling / red emptying), gatherers under it |
  season with its time as a slim bar | research: a big tablet button with the points: opens Upgrades. Small tags hang under the bar for rates and warnings.
  A resource you have never had may be dimmed, not hidden.
- **Top right**: match clock with the menu button; under it small buttons in a column (scoreboard, full map, bug note).
- **Left edge, middle**: a slim strip with a portrait button for the leader/heroes, idle villagers (with count) and control groups, life bar under each.
- **Bottom left: the map** as a diamond set into a stone corner, small zoom buttons (-, +, full map) on the stone.
- **Bottom centre: two panels side by side**: left what's selected (portrait, name on a rule, life bar with numbers, a grid of small stats: attack,
  range, armour, speed, food eaten...), right its commands as tablet buttons in groups (orders, stances, build, train, research) with cost on hover;
  the training queue in the left panel. Nothing selected: both are hidden.
- **Messages**: left, above the map, quiet text on a dark strip.
- **Descriptions** on hover: dark box with a title plaque, cost with icons, text. Never wider than 340.

## Windows
- **Upgrades** (T): stone window with the team colour band, research points on a plaque in the top middle, red close button at the top right corner.
  Two parts under headings: "Village" and "Civilization". Each upgrade is a picture card (relief picture + a side strip with its cost):
  clay = can be bought, coloured picture with the sun emblem = researched, grey = locked, red tint = not enough points. The civilizations are a row
  of large building pictures; choosing one is as before. All rules and texts stay.
- Market, scoreboard, settings, pause menu, lobby, main menu, end of match, bug note: the same panels, headings, tablets.

## Rules
- Nothing may get lost: every button, key, tooltip, number and warning that exists now must still be there and work.
- Looks only: no change in scripts/sim. The HUD may not get slower (it refreshes one part per frame, `_job_now`): keep it that way.
- Public names other files or tests use stay (or change the tests in the same commit).
- `UITheme.stone_panel() inset() plaque() trim(color) tablet_button(icon, size) heading(text) tip(text)` are the shared pieces. Only KIT changes them inside.
