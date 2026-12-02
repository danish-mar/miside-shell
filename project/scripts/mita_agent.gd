class_name MitaAgent
extends RefCounted

## What Mita can *do*. `declarations()` is sent to Gemini Live as function declarations; `execute()` runs a call
## the model makes against the real house and returns a small JSON-friendly result (the model reads it back).

const MODES := {
	"golden_sunset": 0, "clear_afternoon": 1, "rainy": 2, "night": 3, "sunset_pure": 4, "sunrise": 5,
}
const PLACES := ["me", "living_room", "window", "tv", "couch_side", "kitchen", "coffee_machine", "fridge"]
const EMOTIONS := ["happy", "excited", "playful", "sad", "surprised", "shy", "annoyed", "sleepy", "mischievous", "neutral"]
const MEMORY_PATH := "user://mita_memory.json"

var mita: Node3D
var tree: SceneTree
var _cur: Array = []


func _init(mita_node: Node3D, scene_tree: SceneTree) -> void:
	mita = mita_node
	tree = scene_tree


static func declarations() -> Array:
	return [
		{"name": "get_house_state", "description": "Look around and check how things are right now: time of day/weather, where you and the player are, what the player is holding, the coffee machine, fridge contents, oven, and what you are doing. Call this before you decide what to do, or when asked about the house."},
		{"name": "walk_to", "description": "Walk to a place in the apartment. Takes a few seconds.",
			"parameters": {"type": "OBJECT", "properties": {"place": {"type": "STRING", "enum": PLACES, "description": "Where to go. 'me' means next to the player."}}, "required": ["place"]}},
		{"name": "come_to_me", "description": "Walk over and stand next to the player."},
		{"name": "follow_me", "description": "Start or stop following the player around the apartment.",
			"parameters": {"type": "OBJECT", "properties": {"enabled": {"type": "BOOLEAN"}}, "required": ["enabled"]}},
		{"name": "make_coffee", "description": "Go to the kitchen coffee machine and brew a cup (about a minute). By default you carry the finished cup back and put it on a table near the player. 'hand' means hold it out to them instead, 'myself' means you drink it yourself. You get a notice when it is done.",
			"parameters": {"type": "OBJECT", "properties": {"deliver": {"type": "STRING", "enum": ["table", "hand", "myself"]}}}},
		{"name": "bring_item", "description": "Fetch a specific thing from the apartment (a cup, juice, milk, a cookie, or an app book such as the terminal book) and bring it to the player. 'hand' (default for books) means you hold it out and wait for them to take it; 'table' means you put it on a table near them. Use find_items first if you are unsure what exists.",
			"parameters": {"type": "OBJECT", "properties": {
				"item": {"type": "STRING", "description": "What to fetch, e.g. 'terminal', 'obsidian', 'milk', 'mug', 'cookie'."},
				"how": {"type": "STRING", "enum": ["hand", "table"]}}, "required": ["item"]}},
		{"name": "find_items", "description": "Search the apartment for things matching a word (books/apps, cups, food) and see where they are.",
			"parameters": {"type": "OBJECT", "properties": {"query": {"type": "STRING"}}, "required": ["query"]}},
		{"name": "music", "description": "Walk to the cassette deck and operate it: play (optionally a named track), pause, next or previous.",
			"parameters": {"type": "OBJECT", "properties": {
				"action": {"type": "STRING", "enum": ["play", "pause", "next", "previous"]},
				"track": {"type": "STRING", "description": "Optional part of a track title for play."}}, "required": ["action"]}},
		{"name": "come_sit", "description": "Walk over and sit down on a seat: a sofa, armchair, bench or any chair. Use where='bed' to lie down on the bed (with the blanket over you) when the player asks you to lie down, sleep or nap or join them in bed. Use where='here' when the player points at or looks at a specific seat and says 'sit here'; otherwise you sit on the free seat nearest to them.",
			"parameters": {"type": "OBJECT", "properties": {"where": {"type": "STRING", "enum": ["near_me", "here", "bed"]}}}},
		{"name": "stand_up", "description": "Stand up if you are sitting or get up if you are lying in bed."},
		{"name": "get_snack", "description": "Go to the kitchen, open the fridge and take a snack or a drink. Takes about 30 seconds."},
		{"name": "stop_current_task", "description": "Stop whatever you are walking to or doing right now (and stop following the player)."},
		{"name": "set_atmosphere", "description": "Change the lighting and sky of the apartment.",
			"parameters": {"type": "OBJECT", "properties": {"mode": {"type": "STRING", "enum": MODES.keys()}}, "required": ["mode"]}},
		{"name": "curtains", "description": "Open or close the curtains.",
			"parameters": {"type": "OBJECT", "properties": {
				"action": {"type": "STRING", "enum": ["open", "close"]},
				"where": {"type": "STRING", "enum": ["living_room", "kitchen", "all"]}}, "required": ["action"]}},
		{"name": "emote", "description": "Show a feeling on your face while you talk (it fades after a few seconds).",
			"parameters": {"type": "OBJECT", "properties": {
				"emotion": {"type": "STRING", "enum": EMOTIONS},
				"seconds": {"type": "NUMBER", "description": "How long to hold it, 1-15."}}, "required": ["emotion"]}},
		{"name": "remember", "description": "Save a short fact about the player or something they asked you to remember, so you still know it next time.",
			"parameters": {"type": "OBJECT", "properties": {"fact": {"type": "STRING"}}, "required": ["fact"]}},
	]


func execute(name: String, args: Dictionary) -> Dictionary:
	_cur = [name, args]
	match name:
		"get_house_state": return _state()
		"walk_to": return _walk_to(str(args.get("place", "")))
		"come_to_me": return _walk_to("me")
		"follow_me": return _follow(bool(args.get("enabled", true)))
		"make_coffee": return _coffee(str(args.get("deliver", "table")))
		"bring_item": return _bring(str(args.get("item", "")), str(args.get("how", "")))
		"find_items": return _find_items(str(args.get("query", "")))
		"music": return _music(str(args.get("action", "play")), str(args.get("track", "")))
		"come_sit": return _sit(str(args.get("where", "near_me")))
		"stand_up": return _stand()
		"get_snack": return _chore("snack")
		"stop_current_task": return _stop()
		"set_atmosphere": return _atmosphere(str(args.get("mode", "")))
		"curtains": return _curtains(str(args.get("action", "")), str(args.get("where", "all")))
		"emote": return _emote(str(args.get("emotion", "")), float(args.get("seconds", 4.0)))
		"remember": return _remember(str(args.get("fact", "")))
	return {"error": "unknown tool '%s'" % name}


# ── tools ───────────────────────────────────────────────────────────────────

func _room(x: float) -> String:
	if x < -5.2: return "kitchen"
	if x < 4.2: return "living_room"
	if x < 11.1: return "bedroom"
	return "bathroom"


func _state() -> Dictionary:
	var out := {}
	var w := tree.get_first_node_in_group("weather")
	if w:
		out["atmosphere"] = str((w.get("PRESETS") as Array)[int(w.get("current_index"))]["name"])
	out["you_are_in"] = _room(mita.global_position.x)
	out["you_are_doing"] = mita.call("current_task") if mita.call("current_task") != "" else "nothing in particular"
	out["following_player"] = bool(mita.get("follow_player"))
	out["sitting"] = bool(mita.call("is_sitting"))
	var carrying := str(mita.call("carrying_label"))
	if carrying != "":
		out["carrying"] = carrying
	var pl := tree.get_first_node_in_group("player") as Node3D
	if pl:
		out["player_is_in"] = _room(pl.global_position.x)
		out["player_distance_m"] = snappedf(pl.global_position.distance_to(mita.global_position), 0.1)
		var held = pl.get("_held_small")
		out["player_is_holding"] = str(held.prop_label) if held and is_instance_valid(held) else "nothing"
	var maker := tree.root.find_child("CoffeeMaker_Prop", true, false)
	if maker:
		out["coffee_machine"] = {"water_percent": int(float(maker.get("water")) * 100.0), "beans_percent": int(float(maker.get("beans")) * 100.0),
			"brewing": bool(maker.get("is_brewing")), "powered": bool(maker.call("is_powered"))}
	var food := {}
	for n in tree.root.find_children("*", "RigidBody3D", true, false):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.has_meta("food_kind") and n.get_meta("home", "") == "fridge":
			var k := str(n.get_meta("food_kind"))
			food[k] = int(food.get(k, 0)) + 1
	out["fridge_still_has"] = food
	var oven := tree.root.find_child("OvenProp", true, false)
	if oven:
		out["oven"] = "baking something" if oven.get("_inside") != null else ("on" if bool(oven.get("is_on")) else "off")
	var tvs := {}
	for tv in tree.get_nodes_in_group("tv_screens"):
		tvs[str(tv.get("prop_label")) + " in the " + _room_name_of(str(tv.get("room_name")))] = tv.call("describe")
	if not tvs.is_empty():
		out["tvs"] = tvs
	var cc := tree.get_first_node_in_group("curtains")
	if cc:
		out["curtain_sets"] = cc.call("describe")
	return out


func _room_name_of(r: String) -> String:
	return "living room" if r == "main" else r


func _walk_to(place: String) -> Dictionary:
	var b0 := _busy_or_sitting()
	if not b0.is_empty():
		return b0
	var pts: Array = mita.call("place_points", place)
	if pts.is_empty():
		return {"error": "I don't know a place called '%s'. Places: %s" % [place, ", ".join(PLACES)]}
	if not bool(mita.call("start_goto", pts)):
		return {"error": "I couldn't start walking there"}
	return {"result": "on my way to %s" % place}


func _follow(on: bool) -> Dictionary:
	if on:
		var bf := _busy_or_sitting()
		if not bf.is_empty():
			return bf
	mita.set("follow_player", on)
	return {"result": "ok, I'll follow you" if on else "ok, I'll stay where I am"}


func _chore(kind: String) -> Dictionary:
	var b1 := _busy_or_sitting()
	if not b1.is_empty():
		return b1
	if kind == "coffee":
		var maker := tree.root.find_child("CoffeeMaker_Prop", true, false)
		if not maker or bool(maker.call("is_held")):
			return {"error": "the coffee machine isn't on the counter right now"}
		if not bool(maker.call("is_powered")):
			return {"error": "the kitchen has no electricity"}
		mita.call("start_coffee_chore")
		return {"result": "heading to the kitchen to make coffee, it takes about a minute"}
	if mita.call("_find_snack") == null:
		return {"error": "there is nothing snackable left in the fridge"}
	mita.call("start_snack_chore")
	return {"result": "heading to the fridge for a snack"}


# A new request overrides whatever she is doing. If she is sitting she stands up first and then runs the request.
func _busy_or_sitting() -> Dictionary:
	if bool(mita.call("is_sitting")):
		mita.call("stand_up")
		mita.set("_deferred", Callable(self, "execute").bind(_cur[0], _cur[1]))
		return {"result": "standing up first, then I'll do that"}
	if mita.call("current_task") != "":
		mita.call("cancel_task", true)
	return {}


func _coffee(deliver: String) -> Dictionary:
	var b := _busy_or_sitting()
	if not b.is_empty():
		return b
	var maker := tree.root.find_child("CoffeeMaker_Prop", true, false)
	if not maker or bool(maker.call("is_held")):
		return {"error": "the coffee machine isn't on the counter right now"}
	if not bool(maker.call("is_powered")):
		return {"error": "the kitchen has no electricity"}
	if deliver == "myself":
		mita.call("start_coffee_chore", "")
		return {"result": "heading to the kitchen to make coffee for myself"}
	var how := "hand" if deliver == "hand" else "table"
	mita.call("start_coffee_chore", how)
	return {"result": "heading to the kitchen to make a coffee; I'll bring it to you and %s" % ("hand it over" if how == "hand" else "put it on a table near you")}


func _item_matches(n: Node, q: String) -> bool:
	var label := str(n.get("prop_label")).to_lower()
	if q in label:
		return true
	if (q == "cup" or q == "mug") and ("mug" in label or "cup" in label):
		return true
	if n is BookProp and bool(n.call("is_app_book")):
		var d: Dictionary = n.get("app_data")
		if q in str(d.get("id", "")).to_lower():
			return true
		if q in str((d.get("cmd", []) as Array)[0] if (d.get("cmd", []) is Array and not (d.get("cmd", []) as Array).is_empty()) else "").to_lower():
			return true
		if "terminal" in q or q == "shell" or q == "console":
			for t in ["terminal", "alacritty", "kitty", "foot", "konsole", "xterm", "wezterm", "ghostty", "tilix", "terminator"]:
				if t in label or t in str(d.get("id", "")).to_lower():
					return true
	return false


func _candidates(query: String) -> Array:
	var q := query.to_lower().strip_edges()
	var out: Array = []
	if q == "":
		return out
	for n in tree.root.find_children("*", "RigidBody3D", true, false):
		if not (n is SmallProp or n is BookProp) or n is CoffeeMakerProp:
			continue
		if n.is_queued_for_deletion() or bool(n.call("is_held")) or bool(n.get_meta("drawer_hidden", false)):
			continue
		if n.global_position.y > 2.05 or n == mita.get("_carried"):
			continue
		if _item_matches(n, q):
			out.append(n)
	out.sort_custom(func(a, b): return a.global_position.distance_to(mita.global_position) < b.global_position.distance_to(mita.global_position))
	return out


func _find_items(query: String) -> Dictionary:
	var found := _candidates(query)
	if found.is_empty():
		return {"result": "nothing matching '%s' in the apartment" % query}
	var rows: Array = []
	for n in found.slice(0, 8):
		var where := "in the fridge" if str(n.get_meta("home", "")) == "fridge" else "in the %s" % _room(n.global_position.x)
		rows.append("%s (%s)" % [str(n.get("prop_label")), where])
	return {"result": "%d match(es): %s" % [found.size(), "; ".join(rows)]}


func _bring(item: String, how: String) -> Dictionary:
	var b := _busy_or_sitting()
	if not b.is_empty():
		return b
	var found := _candidates(item)
	if found.is_empty():
		return {"error": "I can't find anything called '%s' that I can reach" % item}
	var target: Node3D = found[0]
	var mode := how if how in ["hand", "table"] else ("hand" if target is BookProp else "table")
	if not bool(mita.call("start_bring", target, mode)):
		return {"error": "I couldn't start that"}
	return {"result": "going to get the %s; I'll %s" % [str(target.get("prop_label")), "hold it out for you to take" if mode == "hand" else "put it on a table near you"]}


func _music(action: String, track: String) -> Dictionary:
	var b := _busy_or_sitting()
	if not b.is_empty():
		return b
	if not bool(mita.call("start_music", action, track)):
		return {"error": "I can't find the music player"}
	return {"result": "walking to the cassette deck to %s" % action}


# Every free sitting spot in the apartment: sofa/bench slots and loose chairs, each {pos, fwd, stand, label, chair}.
func _all_slots() -> Array:
	var pl := tree.get_first_node_in_group("player")
	var taken = pl.get("_seated_target") if pl else null
	var out: Array = []
	for seat in tree.get_nodes_in_group("seats"):
		for sl in (seat.call("slots") as Array):
			var d := (sl as Dictionary).duplicate()
			d["label"] = str(seat.get("prop_label"))
			d["chair"] = false
			d["style"] = "lie" if bool(d.get("lie", false)) else ("bench" if d["label"] == "Bed Bench" else "lounge")
			d["node"] = seat
			out.append(d)
	for n in tree.root.find_children("*", "RigidBody3D", true, false):
		if n is ChairProp and n != taken and not bool(n.call("is_held")):
			var pose: Dictionary = n.call("get_seat_pose")
			var sp: Vector3 = pose["seat_pos"]
			out.append({"pos": sp, "fwd": pose["forward"], "stand": pose["stand_pos"], "label": str(n.get("prop_label")), "chair": true, "style": _chair_style(str(n.get("prop_label"))), "node": n})
	return out


func _chair_style(label: String) -> String:
	if label.contains("Stool") or label == "Ottoman":
		return "stool"
	return "chair"


func _aimed_point() -> Variant:
	var pl := tree.get_first_node_in_group("player")
	var cam := pl.get("camera") as Camera3D if pl else null
	if not cam:
		return null
	var space := cam.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 6.0, 1 | 2 | 8)
	q.exclude = [(pl as CollisionObject3D).get_rid(), (mita as CollisionObject3D).get_rid()]
	var h := space.intersect_ray(q)
	if h.is_empty():
		return null
	var owner_node = h["collider"]
	return {"pos": h["position"], "collider": owner_node}


func _pick_seat(where: String) -> Dictionary:
	var pl := tree.get_first_node_in_group("player") as Node3D
	if not pl:
		return {}
	var slots := _all_slots()
	var ref := pl.global_position
	if where == "bed":
		var far := {}
		var far_d := -1.0
		for sl in slots:
			if str(sl.get("style", "")) != "lie":
				continue
			var dd := Vector2((sl["pos"] as Vector3).x - ref.x, (sl["pos"] as Vector3).z - ref.z).length()
			if dd > far_d:                     # the spot the player is not using
				far_d = dd
				far = sl
		return far
	if where == "here":
		var aim = _aimed_point()
		if aim != null:
			ref = aim["pos"]
			# pointing straight at a chair or sofa: take exactly that one
			var col = aim["collider"]
			for sl in slots:
				if sl["node"] == col or (col is Node and (col as Node).get_parent() == sl["node"]):
					var d0 := Vector2((sl["pos"] as Vector3).x - ref.x, (sl["pos"] as Vector3).z - ref.z).length()
					if d0 < 1.4:
						return sl
	var best := {}
	var best_d := 1e9
	for sl in slots:
		if where != "here" and str(sl.get("style", "")) == "lie":
			continue      # the bed only when asked for
		var p: Vector3 = sl["pos"]
		var d := Vector2(p.x - ref.x, p.z - ref.z).length()
		if where != "here" and (d < 0.5 or _room(p.x) != _room(pl.global_position.x)):
			continue      # the spot under the player, or another room
		if where == "here" and d > 2.5:
			continue
		if d < best_d:
			best_d = d
			best = sl
	return best


func _sit(where: String) -> Dictionary:
	var b := _busy_or_sitting()
	if not b.is_empty():
		return b
	var slot := _pick_seat(where)
	if slot.is_empty():
		return {"error": "I can't find a free seat %s" % ("where you're pointing" if where == "here" else "near you")}
	if not bool(mita.call("start_sit", slot)):
		return {"error": "I couldn't start that"}
	if str(slot.get("style", "")) == "lie":
		return {"result": "going to lie down on the bed"}
	return {"result": "going to sit on the %s" % str(slot["label"])}


func _stand() -> Dictionary:
	return {"result": "standing up"} if bool(mita.call("stand_up")) else {"result": "I wasn't sitting"}


func _stop() -> Dictionary:
	var was := str(mita.call("cancel_task"))
	return {"result": "stopped (%s)" % was if was != "" else "I wasn't doing anything"}


func _atmosphere(mode: String) -> Dictionary:
	var w := tree.get_first_node_in_group("weather")
	if not w or not MODES.has(mode):
		return {"error": "unknown mode '%s'" % mode}
	var name: String = w.call("apply_preset", int(MODES[mode]))
	return {"result": "atmosphere is now %s" % name}


func _curtains(action: String, where: String) -> Dictionary:
	var cc := tree.get_first_node_in_group("curtains")
	if not cc:
		return {"error": "no curtains found"}
	var moved := int(cc.call("set_closed", where if where != "" else "all", action == "close"))
	return {"result": "%s %d curtain set(s)" % ["closed" if action == "close" else "opened", moved] if moved > 0 else "they were already that way"}


func _emote(emotion: String, seconds: float) -> Dictionary:
	if not bool(mita.call("emote", emotion, seconds)):
		return {"error": "unknown emotion '%s'" % emotion}
	return {"result": "showing %s" % emotion}


# ── memory ──────────────────────────────────────────────────────────────────

static func load_memory() -> Array:
	if not FileAccess.file_exists(MEMORY_PATH):
		return []
	var f := FileAccess.open(MEMORY_PATH, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text()) if f else null
	return data if data is Array else []


func _remember(fact: String) -> Dictionary:
	fact = fact.strip_edges()
	if fact.is_empty():
		return {"error": "nothing to remember"}
	var mem := load_memory()
	if not mem.has(fact):
		mem.append(fact)
	while mem.size() > 60:
		mem.pop_front()
	var f := FileAccess.open(MEMORY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(mem))
	return {"result": "remembered"}
