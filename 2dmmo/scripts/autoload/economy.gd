extends Node
## Coins, guild trainers, town buy orders and the player market.
## Numbers live in data/economy.json.
##
## Everything is kept in the town state so it is saved and every window
## can draw it:
##   Town.state.players[name].coins     a player's coins
##   Town.state.players[name].learned   recipe ids bought from trainers
##   Town.state.market                  [{"id", "seller", "item", "count", "data", "price"}]
##   Town.state.market_next             the next listing id
##
## How coins move:
## - The town buys anything at a floor price (town buy orders), so
##   gathering always earns a little.
## - Players list items at the market stall at their own price; the seller
##   gets paid even while offline.
## - Coins are spent on recipes from guild trainers (and the Town Cook).
## The server changes everything; windows only read.

const ECONOMY_PATH := "res://data/economy.json"
const Bag := preload("res://scripts/bag.gd")

var config := {}
var _values := {}  # item id -> floor value, worked out once


func _enter_tree() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ECONOMY_PATH))
	config = parsed if parsed is Dictionary else {}


# --- Reading (every window) ---

func coins_of(player_name: String) -> int:
	return int(Town.state.players.get(player_name, {}).get("coins", 0))


func start_coins() -> int:
	return int(config.get("start_coins", 20))


## What the town pays for one of this item. Raw materials are priced by
## tier; crafted things are worth their materials times the craft markup.
func value_of(item_id: String) -> int:
	if not _values.has(item_id):
		_values[item_id] = maxi(0, roundi(_work_out_value(item_id, {})))
	return _values[item_id]


func sell_price(item_id: String) -> int:
	var share := float(config.get("town_buy_orders", {}).get("sell_share", 1.0))
	return maxi(0, floori(value_of(item_id) * share))


func _work_out_value(item_id: String, visiting: Dictionary) -> float:
	var orders: Dictionary = config.get("town_buy_orders", {})
	var overrides: Dictionary = orders.get("raw_overrides", {})
	if overrides.has(item_id):
		return float(overrides[item_id])
	var best := -1.0
	if not visiting.has(item_id):
		visiting[item_id] = true
		for recipe: Dictionary in GameData.recipes:
			var output: Dictionary = recipe.get("output", {})
			if str(output.get("item", "")) != item_id:
				continue
			var total := 0.0
			for input_id: String in recipe.get("inputs", {}):
				total += _work_out_value(input_id, visiting) * int(recipe.inputs[input_id])
			var each := total / maxf(1.0, float(output.get("count", 1))) * float(orders.get("craft_markup", 1.25))
			if best < 0.0 or each < best:
				best = each
		visiting.erase(item_id)
	if best >= 0.0:
		return maxf(1.0, best)
	var tier := str(int(GameData.get_item(item_id).get("tier", 1)))
	return float(orders.get("raw_value_by_tier", {}).get(tier, 1))


## The trainer ranks, lowest first.
func ranks() -> Array:
	return config.get("trainers", {}).get("ranks", [])


func rank_for_tier(tier: int) -> Dictionary:
	for rank: Dictionary in ranks():
		if int(rank.tier) == tier:
			return rank
	return {}


## Recipes of a free rank (Journeyman) are known from the start; a recipe
## can also say "starter": true or false itself.
func is_starter(recipe: Dictionary) -> bool:
	if recipe.has("starter"):
		return bool(recipe.starter)
	return int(rank_for_tier(int(recipe.get("tier", 1))).get("price", 0)) == 0


func recipe_price(recipe: Dictionary) -> int:
	var rank := rank_for_tier(int(recipe.get("tier", 1)))
	return int(rank.get("price", 0)) + int(rank.get("per_level", 0)) * int(recipe.get("level", 1))


func has_learned(player_name: String, recipe_id: String) -> bool:
	return recipe_id in Town.state.players.get(player_name, {}).get("learned", [])


## The recipes a trainer teaches: a guild id, or "cooking" for the Town Cook.
func trainer_recipes(trainer: String) -> Array:
	return GameData.recipes.filter(func(r: Dictionary) -> bool:
		var cooking := str(r.get("skill", "")) == "cooking"
		var mine: bool = cooking if trainer == "cooking" else (not cooking and str(r.get("guild", "")) == trainer)
		return mine and not is_starter(r))


## Has this player reached the level a rank needs (guild or cooking level)?
func rank_open(player_name: String, trainer: String, rank: Dictionary) -> bool:
	var level := Progression.cook_level_of(player_name) if trainer == "cooking" else Progression.level_of(player_name)
	return level >= int(rank.get("guild_level", 1))


## Can this player buy this recipe now? "" if yes, otherwise why not.
func learn_blocker(player_name: String, trainer: String, recipe: Dictionary) -> String:
	if trainer != "cooking" and Town.guild_of(player_name) != trainer:
		return "Only members can train here"
	if has_learned(player_name, str(recipe.id)) or is_starter(recipe):
		return "Known"
	var rank := rank_for_tier(int(recipe.get("tier", 1)))
	if not rank_open(player_name, trainer, rank):
		return "%s rank opens at %s level %d" % [rank.get("name", "?"), "Cooking" if trainer == "cooking" else "guild", int(rank.get("guild_level", 1))]
	if coins_of(player_name) < recipe_price(recipe):
		return "Needs %d coins" % recipe_price(recipe)
	return ""


func market_config() -> Dictionary:
	return config.get("market", {})


func listings() -> Array:
	return Town.state.get("market", [])


func listings_of(player_name: String) -> Array:
	return listings().filter(func(l: Dictionary) -> bool: return l.seller == player_name)


func find_listing(listing_id: int) -> Dictionary:
	for listing: Dictionary in listings():
		if int(listing.id) == listing_id:
			return listing
	return {}


# --- Server helpers ---

## Server: add (or take, with a negative amount) coins.
func give_coins(player_name: String, amount: int) -> void:
	var rec: Dictionary = Town.state.players.get(player_name, {})
	if rec.is_empty():
		return
	rec["coins"] = maxi(0, int(rec.get("coins", 0)) + amount)


func _peer_named(player_name: String) -> int:
	for peer: int in Server._names:
		if Server.name_of(peer) == player_name:
			return peer
	return 0


# --- Requests from players (each runs on the server) ---

## Sell items to the town at its floor price (at the market stall).
@rpc("any_peer", "call_local", "reliable")
func request_sell_to_town(path: String, item_id: String, count: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var bag := Server.bag_of(peer)
	if bag == null or not Town._at(peer, path, "market") or Town.guild_of(player_name) == "":
		return
	var price := sell_price(item_id)
	count = mini(count, bag.count_of(item_id))
	if count <= 0 or price <= 0:
		Server.toast(peer, "The town doesn't buy that")
		return
	if not bag.remove_item(item_id, count):
		return
	give_coins(player_name, price * count)
	Server.count("sold_to_town", item_id, count)
	Server.send_bag(peer)
	Town.publish()
	Server.toast(peer, "Sold %d %s for %d coins" % [count, GameData.item_name(item_id), price * count])


## Buy a recipe from a trainer: a guild hall (trainer = that guild) or the
## Town Cook at the market stall (trainer = "cooking").
@rpc("any_peer", "call_local", "reliable")
func request_learn_recipe(path: String, recipe_id: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var target := Server.reachable(peer, path)
	if target == null:
		return
	var trainer := ""
	if target.get("kind") == "guild_hall":
		trainer = str(target.get("guild_id"))
	elif target.get("kind") == "market":
		trainer = "cooking"
	else:
		return
	var recipe: Dictionary = {}
	for r: Dictionary in trainer_recipes(trainer):
		if r.id == recipe_id:
			recipe = r
	if recipe.is_empty():
		return
	var why := learn_blocker(player_name, trainer, recipe)
	if why != "":
		Server.toast(peer, why)
		return
	var rec: Dictionary = Town.state.players[player_name]
	give_coins(player_name, -recipe_price(recipe))
	var learned: Array = rec.get("learned", [])
	learned.append(recipe_id)
	rec["learned"] = learned
	Server.count("recipe_learned", recipe_id, 1)
	Town.publish()
	var made := str(recipe.output.item)
	Server.toast(peer, "Learned %s for %d coins" % [GameData.item_name(made), recipe_price(recipe)])


## List items on the market at a price each. Gear keeps its quality.
@rpc("any_peer", "call_local", "reliable")
func request_list_item(path: String, item_id: String, count: int, price: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var bag := Server.bag_of(peer)
	if bag == null or not Town._at(peer, path, "market") or Town.guild_of(player_name) == "":
		return
	var cfg := market_config()
	price = clampi(price, 1, int(cfg.get("max_price", 9999)))
	count = mini(count, bag.count_of(item_id))
	if count <= 0:
		return
	if listings_of(player_name).size() >= int(cfg.get("max_listings_per_player", 8)):
		Server.toast(peer, "You have too many items listed. Take one back first.")
		return
	# Gear with different quality becomes separate listings.
	var taken: Array = Trade._take(bag, {item_id: count})
	if not Town.state.has("market"):
		Town.state["market"] = []
	for part: Dictionary in taken:
		var next_id := int(Town.state.get("market_next", 1))
		Town.state["market_next"] = next_id + 1
		Town.state.market.append({"id": next_id, "seller": player_name, "item": item_id,
				"count": int(part.count), "data": part.data, "price": price})
	Server.count("listed", item_id, count)
	Server.send_bag(peer)
	Town.publish()
	Server.toast(peer, "Listed %d %s at %d coins each" % [count, GameData.item_name(item_id), price])


@rpc("any_peer", "call_local", "reliable")
func request_buy_listing(path: String, listing_id: int, count: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var bag := Server.bag_of(peer)
	var listing := find_listing(listing_id)
	if bag == null or listing.is_empty() or not Town._at(peer, path, "market") or Town.guild_of(player_name) == "":
		return
	if listing.seller == player_name:
		Server.toast(peer, "That's your own listing")
		return
	count = mini(count, int(listing.count))
	var cost := int(listing.price) * count
	if count <= 0:
		return
	if coins_of(player_name) < cost:
		Server.toast(peer, "Not enough coins")
		return
	if not bag.has_space_for(str(listing.item), count, listing.data):
		Server.toast(peer, "Not enough room in your bag")
		return
	bag.add_item(str(listing.item), count, listing.data)
	give_coins(player_name, -cost)
	var fee := float(market_config().get("fee", 0.05))
	var paid := maxi(0, cost - ceili(cost * fee))
	give_coins(str(listing.seller), paid)
	listing.count = int(listing.count) - count
	if listing.count <= 0:
		Town.state.market.erase(listing)
	Server.count("bought_market", str(listing.item), count)
	Server.send_bag(peer)
	Town.publish()
	var what := "%d %s" % [count, GameData.item_name(str(listing.item))]
	Server.toast(peer, "Bought %s for %d coins" % [what, cost])
	var seller_peer := _peer_named(str(listing.seller))
	if seller_peer != 0:
		Server.toast(seller_peer, "%s bought %s: you got %d coins" % [player_name, what, paid])


@rpc("any_peer", "call_local", "reliable")
func request_cancel_listing(path: String, listing_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var bag := Server.bag_of(peer)
	var listing := find_listing(listing_id)
	if bag == null or listing.is_empty() or listing.seller != player_name or not Town._at(peer, path, "market"):
		return
	if not bag.has_space_for(str(listing.item), int(listing.count), listing.data):
		Server.toast(peer, "Not enough room in your bag")
		return
	bag.add_item(str(listing.item), int(listing.count), listing.data)
	Town.state.market.erase(listing)
	Server.send_bag(peer)
	Town.publish()
	Server.toast(peer, "Took back %d %s" % [int(listing.count), GameData.item_name(str(listing.item))])
