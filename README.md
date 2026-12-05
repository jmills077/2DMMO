# 2DMMO

A top-down 2D pixel art online game about crafting, built in Godot 4.7 with GDScript.

Each server is a town of crafters preparing for waves of invasion. Players gather, craft, trade, and vote together through their crafting guilds on how to spend the town's resources.

## Playing the current build

1. Pull the latest changes in GitHub Desktop.
2. Open `2dmmo/project.godot` in Godot 4.7 and press **Play** (F5). The first window hosts the world.

### Testing multiplayer on one computer

1. In Godot, open **Debug > Customize Run Instances**.
2. Tick **Enable Multiple Instances** and set the count to 2 or 3.
3. Press **Play**. Each window is a different player: the first hosts, the others join it automatically. The top-left line says who each window is (Tester1, Tester2...).

The Output panel may show an error about the port being in use once per joining window. That is expected: it is the window finding that someone is already hosting, then joining instead.

To play with someone on your home network, start the game with `-- --host` on your computer and `-- --join=YOUR_IP` on theirs.

### Playing in a web browser

Double-click **`play_in_browser.bat`** in the repository folder. It builds the browser version, starts the game server on your PC, and gives you a link anyone can open in Chrome, Edge or Firefox to play. The link is copied for you and opens in your browser. Keep the black window open while people play, and press Enter in it to stop.

```
 Player's browser ──https──▶ Cloudflare quick tunnel ──▶ your PC: web page (build/web)
        │
        └──────────wss──────▶ Cloudflare quick tunnel ──▶ your PC: game server (port 24680)
```

- **First time only:** in Godot, open **Editor > Manage Export Templates** and click **Download and Install**. The script tells you if this is missing. It also downloads Cloudflare's free tunnel tool (`cloudflared.exe`) into `build/`; no account is needed.
- The link looks like `https://xxxx.trycloudflare.com/?server=wss://yyyy.trycloudflare.com`. Add `&name=Bob` to the end to pick a name. It changes every time you run the script.
- The desktop game can join the same server: type the `wss://...` part as the server address.
- The browser can't host a game, so the web version only has a Join button.
- If it can't find Godot, run it from a command prompt with the path: `play_in_browser.bat -Godot "C:\path\to\Godot_v4.7-stable_win64.exe"`. `-Fresh` starts the world over.
- The world is saved on your PC every minute, the same file the `--server` option uses.

| Key | Action |
| --- | --- |
| WASD or arrows | Move |
| E | Interact. To gather: tap E to start the bar, then tap E again while the bar is in the green zone. Miss and the bar shakes red and resets. Also plants saplings and opens town objects. |
| R | Attack the way you last moved (needs a weapon worn) |
| Space | Roll: a quick burst in the direction you are moving |
| I or Tab | Open or close your bag. Click gear to wear it, click worn gear to take it off, click a healing salve to use it |
| C | Open or close your crafting menu (craft anywhere) |
| T | Ask the nearest player to trade (stand right next to them) |
| F5 | Save the world (the host also saves every minute, when anyone leaves, and when it closes) |
| Esc | Close menus |
| F9 | Testing only: refill every rock, sheep, deer, herb and tree for everyone |
| F10 | Testing only: start an invasion now |

## Milestone 1: crafting prototype

- Mine iron and coal rocks in the hills east of the river. Rocks respawn after 45 seconds.
- Fell trees in the forest to the west for logs and saplings. A stump stays bare until you plant a sapling on it, and the sapling grows back in 90 seconds.
- Smelt iron ingots, saw planks, carve handles, and craft an iron sword and a wooden shield (from milestone 3, each guild crafts its own recipes from the C menu).
- Gear has a 20% chance to come out high quality, with one stat raised by 10%. Hover over an item in your bag to see its stats.

## Milestone 2: multiplayer foundation

- Several players share one world. You see each other move, with names over your heads.
- The host decides everything: who mined a rock first, whether a player knows a recipe, and what is in every bag. Players' games only ask.
- Rocks and trees are shared. If one player mines a rock, it is depleted for everyone until it respawns.
- The host saves the world plus each player's position and bag by name, so joining again as the same name picks up where you left off.
- The milestone 1 single-player save is not carried over.

## Milestone 3: towns and guilds

- The first time you play a character, you choose one of six crafting guilds: Blacksmith, Woodworker, Tailor, Leatherworker, Apothecary or Engineer. It is permanent. Names over players' heads are in their guild's color.
- **Town stockpile** (the chest in town): donate raw materials. Each item is 1 point of contribution. Gear can't be donated.
- **Guild halls** (the six banners along the south of town): see a guild's members, contributions, leader and assistant. The top contributor leads the guild and can appoint one assistant there.
- **Round table**: a guild leader proposes an upgrade the stockpile can pay for. Every leader and assistant has a vote; other members advise with their own vote. It passes when more than half of the seats say yes, or when the 5 minute vote ends with more yes than no. The cost comes out of the stockpile and the building appears in town.
- **Personal crafting menu (C)**: craft anywhere, no stations needed. The menu lists only the recipes you know: your guild's starting recipes. Higher-tier recipes are bought from your guild trainer. Anyone can gather anything. Many recipes need another guild's materials, for example a woodworker's bow needs a tailor's string.
- **New materials**: shear sheep in the pasture north of town for wool, hunt deer in the meadow south of town for hide, and pick herbs at the forest edges.
- Upgrades so far: Palisade, Watchtower and Supply Silo. They don't do anything yet; invasions in milestone 4 will use them.

## Player trading

- Stand next to another player and press **T**. They get a "wants to trade with you" prompt with Trade and No thanks buttons.
- The trade window shows what you give and what they give. Add items from your bag with +1 or All, and take them back with -1.
- Both players press **Accept trade**. Changing either offer clears both accepts, so nobody can swap something in at the last second.
- The host checks both bags still hold the items and have room, then swaps everything at once. Crafted gear keeps its quality and stats.
- Cancel, Esc, walking more than about 6 tiles apart, or leaving the game cancels the trade. Nothing changes hands unless both accept.

## Milestone 4, part 1: gear and fighting

- **Gear**: the bag (I) has Weapon, Off-hand and Armor slots. Click a sword, bow, shield, robe or leather armor to wear it. Armor softens every hit you take.
- **Attacking (R)**: a sword hits what's right in front of you. A bow shoots an arrow 50 pixels and uses one arrow. Faster weapons attack more often.
- **Arrows**: anyone can make 5 arrows from 1 log with the button in the bag. An arrow that misses lands on the ground; walk to it and press E to pick it up.
- **Hunting**: deer now have to be killed with a weapon. Their body stays on the ground; press E to skin it for hide (the same timing game as gathering).
- **Wolves** in the south-west woods attack anyone who comes close and give up if you lead them far from home.
- **Health** is the red bar at the top left. It comes back slowly when nothing has hurt you for a few seconds. A healing salve heals 25 straight away.
- **Dying**: your body stays where you fell, lying on its side, and your spirit appears at the graveyard just west of town. A line at the top of the screen says which way your body is. Walk back to it and press E to come back to life there with half your health. Spirits can't gather, craft, trade or fight.

## Milestone 4, part 2: invasions

- For testing, an invasion comes every 10 minutes (the countdown is at the top of the screen), and F10 starts one straight away. The real schedule (1 day, 2 days, 4 days...) comes with the tester server.
- Goblin raiders walk in from both ends of the road and attack the town square. They never attack players. Invasion 1 has 3 raiders, and each one after brings 2 more (up to 15).
- During an invasion the top of the screen shows the raiders left and the town's health (300). Kill every raider and the town holds.
- **Palisade**: raiders are stuck at its gates for 8 seconds, hacking through.
- **Watchtower**: shoots the nearest raider within about 7 tiles every 2 seconds.
- **Spike traps** (engineers craft them): click one in your bag to set it where you stand. The first raider to step on it takes 15 damage.
- **If the town's health runs out**: a built Supply Silo saves the town. The silo is destroyed and the stockpile loses half its stock. With no silo the town falls: the stockpile is emptied and every upgrade is destroyed.

## Art update: animated characters and creatures

- Players, goblin raiders, deer, wolves and sheep are animated: idle, run, roll, chop, mine, kneel (herbs, shearing, skinning), sword, bow, hurt and death. Other windows see the same animation.
- **Male or female**: chosen next to the guild choice the first time you play. Characters made before this update are male.
- Bodies (players and creatures) play their death animation and lie on the ground.
- Trees, rocks, stations and town buildings use the new, bigger art. The palisade is a proper fence.

## Zones, phase 1: Whispering Woods and Stonecrag Highlands

- **Whispering Woods** (tier 2): walk west along the road. Ash and old-oak trees (hardwood logs), resin trees, mushrooms, moonpetal, wild flax, spider webs (silk, rare), a few copper outcrops on the rocky north-east edge, boars, bears (rare, they attack) and a lake with fishing spots (trout, eels).
- **Stonecrag Highlands** (tier 2): take the path north out of the sheep pasture. Copper, tin, coal seams, quartz, silver (rare, in the snow), pines, mountain sage, snowcap (rare), goats to shear for fleece, angry rams to skin for goat hide, and a cold stream with mountain char. Cross the stream at the ford.
- **Home Vale** has a small pond in the south-east corner with small fish.
- A message says which zone you're entering. Fishing works like gathering: stand on the shore and press E.
- Every tier-2 material exists now; the crafting update adds the recipes that use them.
- **Playtest counter**: each save writes `playtest_counts.json` (in Godot's user folder: Project > Open User Data Folder) with how many of each item were gathered and crafted.

## Crafting update: levels, talents, quality and tier 2 recipes

- **Guild levels**: every craft gives guild XP (cooking gives cooking XP). The crafting menu (C) shows your level and the XP each recipe gives.
  - **First craft bonus**: the first time you ever make a recipe you get 3 times its XP extra.
  - **Seasons**: each recipe gives full XP for its first 10 crafts in a season, then half, then a quarter, never below 10%. A season is 7 days for now. Recipes far below your level give half XP.
- **Talents (K)**: each guild level gives a talent point. Each guild has two paths (for example Weaponsmith and Armorsmith); each talent needs the one above it.
- **Guild perks**: at guild level 5 every member gets a personal bonus (blacksmith +10 max health, tailor and apothecary stronger healing, woodworker and engineer keep arrows, leatherworker a wider gathering zone).
- **Quality**: weapons, armor and tools start a short timing game (Heat, Hammer, Quench for a blacksmith). Tap E, Space or click in the green zone. More hits, talents, crafting tools and a focus tonic make better quality: Common, Fine, Superior or Masterwork, each with higher stats. Hover over an item to see its quality and **who made it**.
- **Tier 2 recipes** for every guild, built from the Woods and Highlands materials and still using tier-1 ones (iron ingots, string, straps, cogwheels). Buy them from your guild's trainer (see below).
- **Town stations**: tier-2 gear needs a station in town, voted for at the round table like the palisade: Forge, Sawmill, Loom, Tannery, Alchemy Table, Engineer's Workshop. Their costs need parts from other guilds (the loom needs a woodworker's loom frame, the alchemy table glass vials and copper wire).
- **Tools**: keep a tool in your bag to gather better: bronze pickaxe, bronze axe, skinning knife, fishing rod, tackle bag, gathering satchel (wider green zone and a chance of one extra). Bait, fertilizer and blasting charges are used up as you gather. Forge bellows and sandpaper cloth help blacksmiths and woodworkers craft better quality. A quiver can save arrows.
- **Combat gear for every guild**: blacksmiths make heavy armor (bronze helm, chainmail) and swords, leatherworkers medium armor (studded leather, boots, bear coat), tailors light armor (linen hood, fleece vest, silk robe), woodworkers longbows, staves and shields, engineers crossbows, apothecaries potions. New Head and Feet gear slots.
- **Cooking** (anyone): grilled fish, eel skewer, trout supper and highland char stew. Click a meal in your bag for a timed bonus (faster healing, more max health or more damage). Whetstones and focus tonics work the same way.
- Data: `data/progression.json` (levels, XP, seasons, quality, timing game), `data/talents.json` (talents and perks), new items and recipes in `data/items.json` and `data/recipes.json`, stations in `data/upgrades.json`.

## Economy update: coins, trainers, town buy orders and the market

- **Coins**: every guild member starts with 20 coins. Your coins show under your health bar.
- **Market stall** (town square, next to the round table). Press E for three tabs:
  - **Sell to town**: the town always buys anything at a floor price. Raw materials are priced by tier (rare ones like silver ore and bear hide pay more); crafted things are worth their materials plus 25%.
  - **Player market**: list items at your own price (up to 8 listings). Anyone can buy them, even while you're offline, and you get paid minus a 5% town fee. Gear keeps its quality and maker's mark. Take an unsold listing back any time.
  - **Town Cook**: anyone can buy tier-2 cooking recipes here, unlocked by your Cooking level.
- **Guild trainers** (your guild hall banner, Trainer tab): buy recipes with coins. Ranks: Journeyman (tier 1, known from the start), Expert (tier 2, guild level 2), Master (tier 3, level 10), Artisan (tier 4, level 20). Price = rank price + a bit per recipe level. Master and Artisan recipes come with later zones.
- So every tool, part and material can be crafted yourself or bought from another player.
- Data: `data/economy.json` (starting coins, town prices, trainer ranks and prices, market fee and listing limit).

## World map v2: the island

![The island](tools/world_map/world_map_preview.png)

- The world is now one island, about 384 x 256 tiles, split into 9 zones (plus Gull Isle). Safe in the west, dangerous in the east. The sea around it can't be crossed.
- **Home Vale** (tier 1) sits in the middle of the west, where the river runs past town. Roads now leave town by all four gates.
- **Stonecrag Highlands** moved north-west of town (take the north road to Mistfall Lake). **Whispering Woods** moved south-west (take the west road; it bends south to the forest lake).
- New zones you can walk into, with ground and scenery but no resources yet: **Saltwind Coast** (south), **Sunscorch Scrub** (the plains east of town), **Frostpine Tundra** (the far north and the long west arm), **Mirefen Swamp** (south-east), **Emberpeak** (the volcano in the south-east corner) and **Blighted Wastes** (the east hills: Shatterscar Canyon leads from Wrecker's Point up to Hollowcrown Keep).
- If your saved character stood somewhere that is now sea or rock, they start in town.

## Changing the game without code

- **Items:** `2dmmo/data/items.json` (name, icon, stack size, stats)
- **Recipes:** `2dmmo/data/recipes.json` (guild, inputs, output, tier, level, station; tier 2+ is bought from trainers unless `"starter": true`)
- **Coins, prices and trainers:** `2dmmo/data/economy.json`
- **Guilds:** `2dmmo/data/guilds.json` (name, color, description)
- **Town upgrades:** `2dmmo/data/upgrades.json` (cost, art, where it is drawn on the map)
- **Zones:** `2dmmo/data/zones.json` (each zone's name, tier, small ground details, and every resource node and creature: counts, respawn times, yields). Restart the game to see changes. The file starts with a short guide.
- **Island map:** `2dmmo/data/world_terrain.png` (one pixel = one ground tile) and `2dmmo/data/world_zones.png` (one pixel = which zone the tile is in). You can paint them in Pixelorama, using only the colors listed in `2dmmo/data/world_map.json`. Clear pixels keep Home Vale's hand-made map.
- **Art:** replace any PNG in `2dmmo/art/` with your own art of the same name. Item icons are 16 x 16. World objects can be any size: the bottom row of the picture sits on the tile.
- **Animations:** `2dmmo/art/characters/<male|female|goblin>/<anim>.png` (frames 32 x 40, rows Down, Left, Right, Up) and `2dmmo/art/creatures/<deer|wolf|sheep|sheep_sheared>/<anim>.png` (frames 32 x 32, one row facing right). The number of frames comes from the sheet's width. Frame speeds are listed at the top of `scripts/world/sprite_sets.gd`.
- **Map:** open `scenes/main.tscn` and paint on the Ground layer, or drag rocks and trees around.

## For developers

| Task | Command (run inside `2dmmo/`) |
| --- | --- |
| Run the automated checks | `godot --headless --path . res://tests/smoke_test.tscn` |
| Run the three-player network test | `GODOT=godot tests/net_test.sh` |
| Run a server with no player of its own | `godot --headless --path . -- --server` |
| Export the browser version | `godot --headless --path . --export-release Web ../build/web/index.html` |
| Rebuild scenes from scratch (overwrites map edits) | `godot --headless --path . res://tools/build_scenes.tscn` |
| Regenerate placeholder art (run from the repo root) | `python3 tools/make_placeholder_art.py` |
| Regenerate the island map (repo root; overwrites hand edits to the map pictures) | `python3 tools/world_map/make_world_map.py` |
| Rebuild the extra ground tiles in `art/terrain.png` (repo root) | `python3 tools/world_map/terrain_tiles.py` |
