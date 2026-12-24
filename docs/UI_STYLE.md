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
- **Bottom right: the map** (Matt wanted it there) as a diamond set into a stone corner, small zoom buttons (-, +, full map) on the stone.
- **Bottom centre: two panels side by side**: left what's selected (portrait, name on a rule, life bar with numbers, a grid of small stats: attack,
  range, armour, speed, food eaten...), right its commands as tablet buttons in groups (orders, stances, build, train, research) with cost on hover;
  the training queue in the left panel. Nothing selected: both are hidden.
- **Messages**: bottom left, above the panels, quiet text on a dark strip.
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

## More on layout and flow (seen in the reference game on Matt's PC; measures at 1280x720)
- **Main menu**: a slim full-height panel down the left edge (about 155 wide): logo and version at the top, a boxed column of five wide buttons in the
  middle, links/credits at the bottom. The picture (our living village) fills the rest. Sub-menus open as small windows in the middle.
- **Windows**: stone top edge with a small raised step in the middle, painted band under it, dark title strip with the name on a thin rule, red close
  button at the top right corner, painted band at the bottom. Behind a window opened in a match everything is darkened strongly.
- **Settings**: wide window (about 920 at 100%), centred; its tabs are a separate small panel of buttons attached to its LEFT side (the open one grey). Rows are
  one line each (name left, control right) in two columns, one on a narrow screen, a thin line between rows. Two-way choices are a small switch between two words (No [ ] Yes).
- **Match setup**: one window about 410x275: heading plaque "Map Settings", dropdowns in a row (size, place, type), then player rows: colour dropdown, name or
  AI dropdown, team dropdown at the right; the own row is lit; rules as switches bottom left; big Start button bottom right (grey, saying what's missing).
- **Pause menu**: narrow window, only five buttons (resume, save, settings, resign, main menu). (Ours also needs scoreboard, players, seed, keys: put the
  last three on their own page or fold them, so the first view is calm.)
- **Selection panel**: about 172x90; dark title strip along its top: portrait 24 at the left overlapping the strip, name centred on a rule, under it life
  bar + "100/100" + heart; then two rows of four stats (icon in a box, number right of it). A building shows life, its work in progress as a bar with a
  percent and the icon of the job, and queue slots.
- **Command panel**: the same height right beside it, touching. Orders top left, stances top right (the active one yellow), build buttons as WIDE tablets
  (tools + what they build), delete/dismiss bottom right. Pressing a build button swaps the panel for that list with a back arrow first.
- **Hover box**: always at the same place: directly ABOVE the command panel, same width, fixed height (about 120): title strip with the hotkey at its
  right, text in the middle, cost boxes along the bottom (icon over number, green ground = enough, red = too little, also build time).
  For the top bar the box hangs under the bar, centred.
- **Map corner**: about 210x105, flush with the screen's bottom corner (ours: the right one), stone only below the diamond's two lower edges; - and + at the left,
  "next idle villager" and "all idle villagers (4)" at the right.
- **Building pictures' names**: things that can't be done now are grey tablets, not hidden.

## The icons: names and meanings
Drawn by `tools/art/gen_ui_icons.py` into `mods/core/sprites/icons/ui/ui_<name>.png`; in code `UIIcons.ui_icon("<name>")` (scripts/ui/ui_icons.gd).
Stored at 1 art pixel = 1 pixel: show them at a whole multiple of 24 (or 16) screen pixels with TEXTURE_FILTER_NEAREST, never stretched to an odd size.
Clay icons already hold their light lower edge; tint nothing, the button's ground changes.

| Clay, 24x24, for tablet buttons | Meaning |
|---|---|
| `attack_move` | Attack-move: go there and fight whatever is met |
| `move` | Move |
| `stop` | Stop |
| `gather` | Gather |
| `repair` | Repair |
| `build` | Build |
| `to_arms` | To arms: the villagers fight (bell) |
| `back_to_work` | Back to work |
| `garrison` | Go inside (tower, Palace) |
| `leave` | Come out ("Out", let everyone out) |
| `rally` | Spawn point / rally point |
| `demolish` | Demolish |
| `upgrade` | Upgrade a building or wall |
| `gate_closed` | Gate closed |
| `gate_open` | Gate open |
| `stance_normal` | Stance: normal |
| `stance_aggressive` | Stance: aggressive |
| `stance_guard` | Stance: guard area |
| `auto` | Auto-train |
| `trade` | Trade, Market |
| `send` | Send goods to another player |
| `train` | Train soldiers |
| `research` | Research |
| `produce` | Make goods (fire the kiln) |
| `cancel` | Cancel, not allowed |
| `rotate` | Rotate the building being placed |
| `economy` | Group: houses and economy |
| `military` | Group: military buildings |
| `walls` | Group: defenses (walls, gates, towers) |
| `upgrades` | Upgrades window (our rising sun) |
| `capital` | Village Center |
| `leader` | Leader, heroes |
| `menu` | Menu |
| `list` | List |
| `scoreboard` | Scoreboard |
| `map` | Full map |
| `zoom_in` | Zoom in |
| `zoom_out` | Zoom out |
| `bug` | Bug note |
| `back` | Back |
| `next` | Forward |
| `tick` | Yes, apply, ready |
| `cross` | Close, no, remove a player |
| `plus` | More |
| `minus` | Less |
| `settings` | Settings |
| `play` | Play, start game, single player |
| `pause` | Pause |
| `host` | Open a lobby (host) |
| `join` | Join a lobby |
| `quit` | Quit, leave |
| `resign` | Resign (white flag) |
| `copy` | Copy |
| `folder` | Open folder |
| `dice` | New random map |
| `add_ai` | Add a computer opponent |
| `colour_pick` | Pick a colour |
| `download` | Update, download |
| `reset` | Reset this tab |
| `locked` | Locked |
| `show_me` | Show me / jump to it |
| `alert` | Warning, last alert |
| `view_left` | Turn the view left |
| `view_right` | Turn the view right |
| `idle` | Idle villagers |
| `group` | Control group |
| `sound` | Sound |
| `video` | Graphics |
| `controls` | Keys |
| `benchmark` | Benchmark |

| Colour, 24x24, for dark ground | Meaning |
|---|---|
| `res_food` `res_wood` `res_clay` `res_metal` `res_leather` `res_bricks` `res_research` | The seven resources |
| `season_spring` `season_summer` `season_autumn` `season_winter` | The four seasons |

| Colour, 16x16, for dark ground | Meaning |
|---|---|
| `stat_attack` | Attack |
| `stat_range` | Range |
| `stat_armor` | Armour (the game has no separate pierce armour) |
| `stat_speed` | Speed |
| `stat_life` | Life |
| `stat_food` | Food eaten (upkeep) |
| `stat_carry` | How much they carry |
| `stat_sight` | Line of sight |
| `stat_workers` | Workers, villagers |
| `stat_people` | People, population |
| `stat_soldiers` | Soldiers |
| `stat_time` | Time to build, train, research |
| `stat_bonus` | Damage bonus against a kind |
| `stat_cooldown` | Time between blows |
| `stat_heal` | Healing |
| `stat_house` | House room given |
| `stat_garrison` | How many are inside |
| `stat_warmth` | Warmth, firewood |
| `stat_build` | Building, build speed |
| `stat_idle` | Idle |
| `res_food_s` `res_wood_s` `res_clay_s` `res_metal_s` `res_leather_s` `res_bricks_s` `res_research_s` | Resources, small: costs in descriptions |
