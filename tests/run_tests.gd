extends SceneTree
## The tests of Co-op 06: godot --headless --path . -s res://tests/run_tests.gd [-- --only=part_of_a_test_name]
##
## Every test starts its peers in this one process. Each peer is the main scene of a step in a SubViewport of its own (its own World3D)
## with a SceneMultiplayer of its own (SceneTree.set_multiplayer on the peer's path), and the peers talk over ENet on localhost, as separate
## windows do; a client with the box "Bad connection" ticked talks through its own lag (lag.gd). The keys are one Input for the whole process:
## one press of the key reaches every player's game in the same physics tick, so two players sell in the same moment.
##
## Everything runs at 60 frames a second of the wall clock (Engine.max_fps), one physics tick a frame as in a game, and every number the video
## says is logged as a MEASURED line (series rule 36). Waits are in seconds of the wall clock: ENet and the lag run on it.

const STEPS := ["step_00_start", "step_01_the_ship", "step_02_sell_it", "step_03_one_state_on_the_host", "step_04_the_day_ends", "step_05_the_quota"]
const STEP_1 := "step_01_the_ship"
const STEP_2 := "step_02_sell_it"
const STEP_3 := "step_03_one_state_on_the_host"
const STEP_4 := "step_04_the_day_ends"
const STEP_5 := "step_05_the_quota"
const SHIP := Vector3(0.0, 0.0, 10.0) ## The middle of the ship, and the terminal at its south wall.
const TERMINAL := Vector3(0.0, 0.0, 14.45)
const WAIT_SECONDS := 25.0 ## How long a test waits for the network before it fails: on the bad connection a join takes up to ten seconds when its first packets are lost.
const ROOMS := 12
const PER_ROOM := 2
const ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "interact", "drop", "next_slot", "previous_slot"]

var failures := 0
var _peers: Array[Dictionary] = [] ## {viewport, main, path}
var _log := ErrorLog.new() ## Every error and warning the engine prints while a test runs.


## The engine's errors and warnings, kept in a list: a test that passes while the engine prints an error did not pass.
class ErrorLog extends Logger:
	var _mutex := Mutex.new()
	var _lines: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_mutex.lock()
		_lines.append("%s: %s (%s, %s:%d)" % ["warning" if error_type == ERROR_TYPE_WARNING else "error", rationale if not rationale.is_empty() else code, function, file.get_file(), line])
		_mutex.unlock()

	## The lines since the last call.
	func taken() -> Array[String]:
		_mutex.lock()
		var out := _lines.duplicate()
		_lines.clear()
		_mutex.unlock()
		return out


func _initialize() -> void:
	OS.add_logger(_log)
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	var only := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	var tests: Array[Callable] = [
		test_every_step_loads,
		test_step_1_no_room_grows_where_the_ship_stands,
		test_step_1_everybody_starts_on_board,
		test_step_2_one_player_sells,
		test_step_2_two_players_sell_at_once_and_are_paid_twice,
		test_step_2_a_late_joiner_has_no_money,
		test_step_3_two_players_sell_at_once_and_are_paid_once,
		test_step_3_six_players_sell_at_once,
		test_step_3_a_late_joiner_has_the_money,
		test_step_3_the_host_refuses,
		test_step_3_one_takes_while_the_other_sells,
		test_step_4_the_day_ends,
		test_step_4_every_game_counts_the_same_time,
		test_step_5_the_quota_is_met,
		test_step_5_the_quota_is_missed_and_a_new_run_starts,
		test_step_5_a_late_joiner_has_day_quota_and_money,
		test_step_5_six_players_take_drop_and_sell_at_random,
		test_step_5_the_host_leaves_and_a_new_game_starts,
	]
	var ran := 0
	for test: Callable in tests:
		if not only.is_empty() and not String(test.get_method()).contains(only):
			continue
		ran += 1
		await test.call()
		engine_is_quiet(String(test.get_method()))
	print("TESTS %s: %d failures in %d tests" % ["PASS" if failures == 0 and ran > 0 else "FAIL", failures, ran])
	quit(1 if failures > 0 or ran == 0 else 0)


## Called at the end of a test: the engine printed no error and no warning while it ran.
func engine_is_quiet(test: String) -> void:
	var lines := _log.taken()
	check(lines.is_empty(), "%s: the engine printed no error and no warning%s" % [test, "" if lines.is_empty() else " (%d: %s)" % [lines.size(), lines[0]]])


func check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		failures += 1
		printerr("  FAIL ", what)


# ---------------------------------------------------------------- peers in one process

func start_peers(step: String, count: int) -> Array[Dictionary]:
	var scene: PackedScene = load("res://steps/%s/main.tscn" % step)
	for i: int in count:
		var viewport := SubViewport.new()
		viewport.name = "Peer%d" % (i + 1)
		viewport.own_world_3d = true
		viewport.size = Vector2i(320, 180)
		root.add_child(viewport)
		var main := scene.instantiate()
		var path := NodePath("%s/%s" % [viewport.get_path(), main.name])
		set_multiplayer(SceneMultiplayer.new(), path)
		viewport.add_child(main)
		_peers.append({viewport = viewport, main = main, path = path})
	await process_frame
	return _peers.duplicate()


## Leaves the network and frees the scene of every peer in the same frame, clients first, so no body runs a tick without its peer.
func stop_peers() -> void:
	_peers.reverse()
	for peer: Dictionary in _peers:
		var main: Node = peer.main
		main.multiplayer.multiplayer_peer = null
		(peer.viewport as Node).free()
		set_multiplayer(null, peer.path)
	_peers.clear()
	for action: String in ACTIONS:
		Input.action_release(action)
	await process_frame


## A closed window: the game's peer goes and its scene is freed in the same frame, as the end of a process does.
func close_window(peer: Dictionary) -> void:
	(peer.main as Node).multiplayer.multiplayer_peer = null
	(peer.viewport as Node).free()
	set_multiplayer(null, peer.path)
	_peers.erase(peer)
	await process_frame


func wait_for(done: Callable, seconds := WAIT_SECONDS) -> bool:
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < seconds * 1000.0:
		if done.call():
			return true
		await process_frame
	return bool(done.call())


## Waits the given seconds of the wall clock, frame by frame.
func pause(seconds: float) -> void:
	await wait_for(func() -> bool: return false, seconds)


func frames(count: int) -> void:
	for i: int in count:
		await physics_frame


func main_of(peer: Dictionary) -> Node:
	return peer.main as Node


func lobby_of(peer: Dictionary) -> Dictionary:
	return main_of(peer).get("lobby") as Dictionary


func names_of(peer: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in lobby_of(peer).values():
		out.append(String(entry.name))
	return out


func status_of(peer: Dictionary) -> String:
	return (main_of(peer).get("status") as Label).text


func set_name_of(peer: Dictionary, text: String) -> void:
	(main_of(peer).get("player_name") as LineEdit).text = text


func body(peer: Dictionary, id: int) -> CharacterBody3D:
	return main_of(peer).get_node_or_null("Players/%d" % id) as CharacterBody3D


func bodies(peer: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for child: Node in main_of(peer).get_node("Players").get_children():
		if not child.is_queued_for_deletion():
			names.append(String(child.name))
	names.sort()
	return names


func peer_id(peer: Dictionary) -> int:
	return main_of(peer).multiplayer.get_unique_id()


func press(peer: Dictionary, button_path: String) -> void:
	((main_of(peer).get_node(button_path)) as Button).pressed.emit()


## The host takes the first peer, the others join one after the other, each with the name given, as people press the buttons; the peers listed in
## `bad` tick the box "Bad connection" first. Waits until every peer in the lobby holds the same list.
func fill_lobby(peers: Array[Dictionary], names: Array[String], bad: Array[int] = []) -> bool:
	set_name_of(peers[0], names[0])
	main_of(peers[0]).call("host")
	for i: int in range(1, names.size()):
		set_name_of(peers[i], names[i])
		var box := main_of(peers[i]).get_node_or_null("UI/Menu/Box/BadConnection") as CheckBox
		if box != null:
			box.button_pressed = i in bad
		main_of(peers[i]).call("join")
		if not await wait_for(func() -> bool: return lobby_of(peers[0]).size() == i + 1):
			return false
	return await wait_for(func() -> bool:
		for i: int in names.size():
			if lobby_of(peers[i]).size() != names.size():
				return false
		return true)


## Lobby, every flag up, Start: waits until every game holds a body for every player.
func start_the_run(peers: Array[Dictionary], names: Array[String], bad: Array[int] = []) -> bool:
	if not await fill_lobby(peers, names, bad):
		return false
	for i: int in range(1, names.size()):
		press(peers[i], "UI/Lobby/Box/Ready")
	var start := main_of(peers[0]).get("start_button") as Button
	if not await wait_for(func() -> bool: return not start.disabled):
		return false
	press(peers[0], "UI/Lobby/Box/Start")
	return await wait_for(func() -> bool:
		for i: int in names.size():
			if bodies(peers[i]).size() != names.size():
				return false
		return true)



# ---------------------------------------------------------------- the facility and the bodies

func facility_of(peer: Dictionary) -> Node3D:
	return main_of(peer).get("facility") as Node3D


func layout_of(peer: Dictionary) -> RefCounted:
	return facility_of(peer).get("layout") as RefCounted


func doors_of(peer: Dictionary) -> Array:
	return facility_of(peer).get("doors") as Array


func door_state(peer: Dictionary, index: int) -> int:
	return int((doors_of(peer)[index] as Node).get("opened_from"))


func hinge_angle(peer: Dictionary, index: int) -> float:
	return ((doors_of(peer)[index] as Node).get_node("Hinge") as Node3D).rotation.y


## The first door that has the start room (cell 0, 0) on one of its two sides.
func door_of_the_start_room(peer: Dictionary) -> int:
	var connections: Array = layout_of(peer).get("doors")
	for index: int in connections.size():
		if connections[index][0] == Vector2i.ZERO or connections[index][1] == Vector2i.ZERO:
			return index
	return -1


## A point on the floor `distance` metres in front of the door, on its +Z side (side 1) or on its -Z side (side -1).
func in_front_of(peer: Dictionary, index: int, side: int, distance: float) -> Vector3:
	var door := doors_of(peer)[index] as Node3D
	return door.global_position + door.global_basis.z * side * distance


## Every body is put at the spot in every game, facing `yaw`: on the host, which moves it from step 3 on, and in every copy.
func place(peers: Array[Dictionary], id: int, spot: Vector3, yaw: float) -> void:
	for peer: Dictionary in peers:
		var each := body(peer, id)
		each.global_position = spot
		each.rotation.y = yaw
		each.velocity = Vector3.ZERO
		if each.get("snapshots") != null:
			(each.get("snapshots") as Array).clear()


# ---------------------------------------------------------------- the scrap

func pieces(peer: Dictionary) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child: Node in main_of(peer).get_node("Scrap").get_children():
		if not child.is_queued_for_deletion():
			out.append(child as Node3D)
	return out


func piece(peer: Dictionary, name: String) -> Node3D:
	return main_of(peer).get_node_or_null("Scrap/" + name) as Node3D


func holder(peer: Dictionary, name: String) -> int:
	return int(piece(peer, name).get("holder"))


func inventory(peer: Dictionary, id: int) -> Node:
	return body(peer, id).get_node("Inventory")


func own_inventory(peer: Dictionary) -> Node:
	return inventory(peer, peer_id(peer))


func prompt(peer: Dictionary) -> String:
	return (own_inventory(peer).get_node("Prompt") as Label).text


## The players who hold the piece in their own game: what each of them sees in the hand.
func owners(peers: Array[Dictionary], name: String) -> Array[int]:
	var out: Array[int] = []
	for peer: Dictionary in peers:
		if holder(peer, name) == peer_id(peer):
			out.append(peer_id(peer))
	return out


## What one game knows about every piece, as one text: two games agree when the texts are equal.
func known(peer: Dictionary) -> String:
	var lines := PackedStringArray()
	for each: Node3D in pieces(peer):
		var on_the_floor := int(each.get("holder")) == 0
		var spot := each.get("spot") as Transform3D
		lines.append("%s %d $%s %s" % [each.name, int(each.get("kind")), each.get("value"), "floor %.3v" % spot.origin if on_the_floor
				else "holder %d slot %d" % [int(each.get("holder")), int(each.get("slot")) if each.get("slot") != null else 0]])
	lines.sort()
	return "\n".join(lines)


func all_agree(peers: Array[Dictionary]) -> bool:
	for peer: Dictionary in peers:
		if known(peer) != known(peers[0]):
			return false
	return true


## Every piece is there once in every game, and no two pieces share a slot of one player.
func nothing_twice_nothing_lost(peers: Array[Dictionary], count := ROOMS * PER_ROOM) -> bool:
	for peer: Dictionary in peers:
		if pieces(peer).size() != count:
			return false
		var taken := {}
		for each: Node3D in pieces(peer):
			var id := int(each.get("holder"))
			if id == 0:
				continue
			var key := "%d/%d" % [id, int(each.get("slot")) if each.get("slot") != null else 0]
			if taken.has(key) or body(peer, id) == null:
				return false
			taken[key] = true
	return true


## The piece lies at the spot in every game.
func put_piece(peers: Array[Dictionary], name: String, spot: Vector3) -> void:
	for peer: Dictionary in peers:
		piece(peer, name).set("holder", 0)
		piece(peer, name).set("spot", Transform3D(Basis.IDENTITY, spot))


## The player stands `distance` metres from the spot, in the direction `angle`, and looks at it.
func stand_and_look(peers: Array[Dictionary], peer: Dictionary, spot: Vector3, angle: float, distance := 1.4) -> void:
	var id := peer_id(peer)
	place(peers, id, spot + Vector3(sin(angle), 0.0, cos(angle)) * distance, angle)
	(body(peer, id).get_node("Head") as Node3D).rotation.x = -atan2(1.4, distance)


## Every player looks at the piece in its own game.
func all_look_at(players: Array[Dictionary], name: String) -> bool:
	return players.all(func(peer: Dictionary) -> bool:
		var seen := own_inventory(peer).get("looked_at") as Node
		return seen != null and seen.name == name)


## A key, pressed and let go again: every game reads it in the same physics tick. With `who`, only that player's game reads it.
func tap(action: String, who: Array[Dictionary] = []) -> void:
	var off: Array[Node] = []
	for peer: Dictionary in _peers:
		if not who.is_empty() and not who.any(func(one: Dictionary) -> bool: return one.main == peer.main):
			for id: String in bodies(peer):
				if id.to_int() == peer_id(peer):
					off.append(own_inventory(peer))
	for each: Node in off:
		each.set_physics_process(false)
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)
	await frames(1)
	for each: Node in off:
		if is_instance_valid(each):
			each.set_physics_process(true)


## Mia hosts, the others join and the run starts. Everyone stands around the middle of the first room and looks at the piece Scrap0 there.
func circle(step: String, names: Array[String], bad: Array[int] = []) -> Array[Dictionary]:
	var peers := await start_peers(step, names.size())
	check(await start_the_run(peers, names, bad), "%s: %d players are in the run%s" % [step, names.size(),
			", %d on the bad connection" % bad.size() if not bad.is_empty() else ""])
	check(await wait_for(func() -> bool: return peers.all(func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM)),
			"every game has the %d pieces" % (ROOMS * PER_ROOM))
	await gather(peers)
	return peers


## Everyone stands around the piece in the middle of the first room, and every other piece of that room is out of the way.
func gather(peers: Array[Dictionary], name := "Scrap0") -> void:
	put_piece(peers, name, Vector3.ZERO)
	for i: int in peers.size():
		stand_and_look(peers, peers[i], Vector3.ZERO, i * TAU / peers.size())
	await pause(0.7) # until no answer of the host from before is on its way: it would move the own body back
	check(await wait_for(func() -> bool: return all_look_at(peers, name)), "everyone looks at %s" % name)


## True when the sound of the piece ("TakeSound" or "DropSound") plays in every one of the games within a second and a half.
func heard(peers: Array[Dictionary], name: String, sound: String) -> bool:
	var silent := peers.duplicate()
	return await wait_for(func() -> bool:
		for peer: Dictionary in silent.duplicate():
			if (piece(peer, name).get_node(sound) as AudioStreamPlayer3D).playing:
				silent.erase(peer)
		return silent.is_empty(), 1.5)


func any_sound(peer: Dictionary) -> bool:
	return pieces(peer).any(func(each: Node3D) -> bool:
		return (each.get_node("TakeSound") as AudioStreamPlayer3D).playing or (each.get_node("DropSound") as AudioStreamPlayer3D).playing)


func name_of(peer: Dictionary) -> String:
	return String(body(peer, peer_id(peer)).get("tag_text"))


# ---------------------------------------------------------------- the tests


# ---------------------------------------------------------------- the ship and the run

func run_of(peer: Dictionary) -> Node:
	return main_of(peer).get_node_or_null("Run")


func money_of(peer: Dictionary) -> int:
	return int((run_of(peer) if run_of(peer) != null else main_of(peer).get_node("Ship/Terminal")).get("money"))


## What the window reads in one of the boxes on top.
func reads(peer: Dictionary, box: String) -> String:
	return (main_of(peer).get_node("UI/Run/Boxes/%s/Number" % box) as Label).text


func card_of(peer: Dictionary) -> Control:
	return main_of(peer).get_node("UI/Card") as Control


func card_title_of(peer: Dictionary) -> String:
	return (card_of(peer).get_node("Box/Title") as Label).text


## The title and the line of the card in every game, one after the other: "QUOTA MET, $540 of $500".
func cards_read(peers: Array[Dictionary], text: String) -> bool:
	return peers.all(func(peer: Dictionary) -> bool: return card_of(peer).visible and "%s, %s" % [card_title_of(peer), (card_of(peer).get_node("Box/Line") as Label).text] == text)


func is_on_board(spot: Vector3) -> bool:
	return absf(spot.x - SHIP.x) < 5.0 and absf(spot.z - SHIP.z) < 5.0


func value_of(peer: Dictionary, names: Array[String]) -> int:
	var total := 0
	for name: String in names:
		total += int(piece(peer, name).get("value"))
	return total


func everyone(peers: Array[Dictionary], what: Callable, seconds := WAIT_SECONDS) -> bool:
	return await wait_for(func() -> bool: return peers.all(what), seconds)


## The run with these players, every game with every piece.
func crew(step: String, names: Array[String], bad: Array[int] = [], day_seconds := 600.0) -> Array[Dictionary]:
	var peers := await start_peers(step, names.size())
	if run_of(peers[0]) != null and run_of(peers[0]).get("day_seconds") != null:
		run_of(peers[0]).set("day_seconds", day_seconds)
	check(await start_the_run(peers, names, bad), "%s: %d players are in the run%s" % [step, names.size(), ", %d on the bad connection" % bad.size() if not bad.is_empty() else ""])
	check(await everyone(peers, func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM), "every game has the %d pieces" % (ROOMS * PER_ROOM))
	return peers


## The first pieces that still lie outside go on the floor of the ship, in two rows. Returns their names.
func bring_on_board(peers: Array[Dictionary], count: int) -> Array[String]:
	var names: Array[String] = []
	for each: Node3D in pieces(peers[0]):
		if names.size() < count and int(each.get("holder")) == 0 and not is_on_board((each.get("spot") as Transform3D).origin):
			put_piece(peers, each.name, SHIP + Vector3(-3.6 + (names.size() % 6) * 0.6, 0.0, -2.0 + floori(names.size() / 6.0) * 0.8))
			names.append(String(each.name))
	return names


## The players stand in an arc in front of the terminal and look at it.
func go_to_the_terminal(peers: Array[Dictionary], players: Array[Dictionary]) -> void:
	for i: int in players.size():
		stand_and_look(peers, players[i], TERMINAL, PI + (i - (players.size() - 1) / 2.0) * 0.48, 1.9)
		(body(players[i], peer_id(players[i])).get_node("Head") as Node3D).rotation.x = -0.3
	await pause(0.7) # until no answer of the host from before is on its way: it would move the own body back
	check(await everyone(players, func(peer: Dictionary) -> bool: return own_inventory(peer).get("terminal") != null), "%d players look at the terminal" % players.size())


func end_the_day(peers: Array[Dictionary]) -> void:
	var run := run_of(peers[0])
	run.set("time_left", 0.001)
	await wait_for(func() -> bool: return float(run.get("time_left")) > 0.001 or run.get("over") == true)


func same_facility(peers: Array[Dictionary]) -> bool:
	return peers.all(func(peer: Dictionary) -> bool: return door_names(peer) == door_names(peers[0]) and facility_of(peer).get("layout_seed") == facility_of(peers[0]).get("layout_seed"))


func door_names(peer: Dictionary) -> String:
	return " ".join(doors_of(peer).map(func(door: Node) -> String: return String(door.name)))


func join_late(peers: Array[Dictionary], name: String, bad: bool) -> bool:
	var late: Dictionary = peers[-1]
	set_name_of(late, name)
	(main_of(late).get_node("UI/Menu/Box/BadConnection") as CheckBox).button_pressed = bad
	main_of(late).call("join")
	return await everyone(peers, func(peer: Dictionary) -> bool: return bodies(peer).size() == peers.size())


# ---------------------------------------------------------------- the tests

func test_every_step_loads() -> void:
	print("every step's main scene runs")
	for step: String in STEPS:
		var peers := await start_peers(step, 1)
		await frames(10)
		check(is_instance_valid(peers[0].main), "%s: main.tscn runs" % step)
		await stop_peers()


func test_step_1_no_room_grows_where_the_ship_stands() -> void:
	print("step 1: the cell of the ship stays free")
	for step: String in ["step_00_start", STEP_1]:
		var layouts: GDScript = load("res://steps/%s/layout.gd" % step)
		var in_the_way := 0
		var full := 0
		for layout_seed: int in range(1, 1001):
			var layout: RefCounted = layouts.call("generate", layout_seed, ROOMS)
			var cells: Array = layout.get("cells")
			in_the_way += int(cells.has(Vector2i.DOWN))
			full += int(cells.size() == ROOMS)
		print("MEASURED %s: a room stands where the ship is in %d of 1000 facilities" % [step, in_the_way])
		check(full == 1000, "%s: every facility has %d rooms" % [step, ROOMS])
		check(in_the_way == 0 if step == STEP_1 else in_the_way > 0, "%s: %d rooms in the cell of the ship" % [step, in_the_way])


func test_step_1_everybody_starts_on_board() -> void:
	print("step 1: six players start in the ship, and the way into the facility is open")
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Zoe", "Finn"]
	var peers := await crew(STEP_1, names)
	await pause(0.5)
	check(peers.all(func(peer: Dictionary) -> bool: return bodies(peer).all(func(id: String) -> bool:
		var spot := body(peer, id.to_int()).global_position
		return is_on_board(spot) and absf(spot.y) < 0.05)), "every body stands on the floor of the ship, in every game")
	var lea := body(peers[2], peer_id(peers[2]))
	place(peers, peer_id(peers[2]), Vector3(0.0, 0.0, 7.0), 0.0)
	await pause(0.7)
	Input.action_press("move_forward")
	await pause(1.2)
	Input.action_release("move_forward")
	check(lea.global_position.z < 4.0, "Lea walks out into the first room (z %.1f)" % lea.global_position.z)
	await stop_peers()


func test_step_2_one_player_sells() -> void:
	print("step 2: Jonas sells what lies on board, and only that")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_2, names)
	await go_to_the_terminal(peers, [peers[1]])
	check(prompt(peers[1]) == "Drop scrap in the ship to sell it", "an empty ship: \"%s\"" % prompt(peers[1]))
	var sold := bring_on_board(peers, 3)
	var total := value_of(peers[0], sold)
	await frames(3)
	check(prompt(peers[1]) == "E  sell the scrap on board: $%d" % total, "the prompt: \"%s\"" % prompt(peers[1]))
	await tap("interact", [peers[1]])
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == total and reads(peer, "Money") == "$%d" % total), "every game reads $%d" % total)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM - 3 and piece(peer, sold[0]) == null), "the three pieces are gone, the others are still there")
	check(peers.all(func(peer: Dictionary) -> bool: return (main_of(peer).get_node("UI/News") as Label).text == "Jonas sold scrap for $%d" % total), "every game reads who sold it")
	await stop_peers()


## Rounds in which Jonas and Lea sell the same pieces in the same tick. Returns in how many of them they were paid twice.
func sell_at_once(peers: Array[Dictionary], sellers: Array[Dictionary], rounds: int) -> int:
	var twice := 0
	await go_to_the_terminal(peers, sellers)
	for i: int in rounds:
		var before := money_of(peers[0])
		var total := value_of(peers[0], bring_on_board(peers, 2))
		await frames(3)
		await tap("interact", sellers)
		await pause(0.6 if sellers.size() < 3 else 1.5)
		twice += int(money_of(peers[0]) - before == total * 2)
		if money_of(peers[0]) - before != total * 2:
			check(money_of(peers[0]) - before == total, "round %d: $%d for $%d" % [i + 1, money_of(peers[0]) - before, total])
	return twice


func test_step_2_two_players_sell_at_once_and_are_paid_twice() -> void:
	print("step 2: Jonas and Lea press E at the terminal in the same tick")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_2, names)
	var twice := await sell_at_once(peers, [peers[1], peers[2]], 10)
	print("MEASURED step 2, Jonas and Lea sell in one tick, 10 rounds: paid twice in %d" % twice)
	check(twice >= 5, "the same scrap is paid twice")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == money_of(peers[0])), "and every game agrees on the wrong sum")
	await stop_peers()


func test_step_2_a_late_joiner_has_no_money() -> void:
	print("step 2: Ben joins after the sale")
	var names: Array[String] = ["Mia", "Jonas"]
	var peers := await crew(STEP_2, names)
	await go_to_the_terminal(peers, [peers[1]])
	var total := value_of(peers[0], bring_on_board(peers, 3))
	await tap("interact", [peers[1]])
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == total), "Mia and Jonas have $%d" % total)
	peers.append((await start_peers(STEP_2, 1))[-1])
	check(await join_late(peers, "Ben", false), "Ben is in the run")
	await pause(1.0)
	check(reads(peers[2], "Money") == "$0" and reads(peers[0], "Money") == "$%d" % total, "Ben reads $0, Mia reads $%d" % total)
	await stop_peers()


func test_step_3_two_players_sell_at_once_and_are_paid_once() -> void:
	print("step 3: Jonas and Lea press E at the terminal in the same tick")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_3, names)
	var twice := await sell_at_once(peers, [peers[1], peers[2]], 10)
	print("MEASURED step 3, Jonas and Lea sell in one tick, 10 rounds: paid twice in %d" % twice)
	check(twice == 0, "the same scrap is paid once")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == money_of(peers[0]) and reads(peer, "Money") == "$%d" % money_of(peers[0])), "every game reads the same sum")
	await stop_peers()


func test_step_3_six_players_sell_at_once() -> void:
	print("step 3: six players press E at the terminal in the same tick, two of them on the bad connection")
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Zoe", "Finn"]
	var peers := await crew(STEP_3, names, [2, 4])
	var twice := await sell_at_once(peers, peers, 5)
	check(twice == 0, "the same scrap is paid once, in 5 rounds")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == money_of(peers[0])), "every game has the same sum ($%d)" % money_of(peers[0]))
	await stop_peers()


func test_step_3_a_late_joiner_has_the_money() -> void:
	print("step 3: Ben joins after the sale, on a good and on a bad connection")
	for bad: bool in [false, true]:
		var names: Array[String] = ["Mia", "Jonas"]
		var peers := await crew(STEP_3, names)
		await go_to_the_terminal(peers, [peers[1]])
		var total := value_of(peers[0], bring_on_board(peers, 3))
		await tap("interact", [peers[1]])
		await pause(1.0)
		peers.append((await start_peers(STEP_3, 1))[-1])
		check(await join_late(peers, "Ben", bad), "Ben is in the run%s" % (", on the bad connection" if bad else ""))
		check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Money") == "$%d" % total, 5.0), "all three read $%d" % total)
		check(not (main_of(peers[2]).get_node("UI/News") as Label).visible, "Ben reads no message about a sale from before")
		await stop_peers()


func test_step_3_the_host_refuses() -> void:
	print("step 3: a player who is not at the terminal sells nothing, and nobody sells what is outside or in a slot")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_3, names)
	var sold := bring_on_board(peers, 2)
	var total := value_of(peers[0], sold)
	place(peers, peer_id(peers[1]), Vector3(0.0, 0.0, 6.0), 0.0)
	await pause(0.7)
	(main_of(peers[1]).get_node("Ship/Terminal") as Node).rpc_id(1, "ask_to_sell")
	await pause(0.7)
	check(money_of(peers[0]) == 0 and piece(peers[0], sold[0]) != null, "Jonas is 8 m away: nothing is sold")
	var kept := "Scrap20"
	for peer: Dictionary in peers:
		piece(peer, kept).set("holder", peer_id(peers[1]))
	await go_to_the_terminal(peers, [peers[1]])
	await tap("interact", [peers[1]])
	check(await everyone(peers, func(peer: Dictionary) -> bool: return money_of(peer) == total), "at the terminal he sells the two pieces on board for $%d" % total)
	check(holder(peers[0], kept) == peer_id(peers[1]) and pieces(peers[0]).size() == ROOMS * PER_ROOM - 2, "the piece in his slot and the ones outside stay")
	await stop_peers()


func test_step_3_one_takes_while_the_other_sells() -> void:
	print("step 3: one takes a piece from the floor of the ship in the tick in which the other sells it, by turns")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_3, names)
	var sold := 0
	for i: int in 8:
		var before := money_of(peers[0])
		var name: String = (bring_on_board(peers, 1))[0]
		var value := value_of(peers[0], [name])
		var seller := peers[1 + i % 2]
		var taker := peers[2 - i % 2]
		put_piece(peers, name, SHIP)
		stand_and_look(peers, taker, SHIP, 0.0)
		await go_to_the_terminal(peers, [seller])
		check(await wait_for(func() -> bool: return all_look_at([taker], name)), "round %d: one looks at the piece, the other at the terminal" % (i + 1))
		await tap("interact", [peers[1], peers[2]])
		await pause(0.8)
		var gone := piece(peers[0], name) == null
		sold += int(gone)
		check(money_of(peers[0]) - before == (value if gone else 0), "it is %s" % ("sold and gone" if gone else "in a hand and not paid"))
		check(own_inventory(taker).get("asked") == null, "the taker waits for no answer")
		if not gone:
			await tap("drop", [taker])
			await pause(0.3)
			put_piece(peers, name, Vector3(30.0, 0.0, 30.0))
	print("MEASURED step 3, one takes and the other sells in one tick, 8 rounds: sold in %d" % sold)
	check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows the same about every piece")
	await stop_peers()


func test_step_4_the_day_ends() -> void:
	print("step 4: what is on board stays, what is outside is lost, and every game gets the next facility")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_4, names, [2])
	var jonas := peer_id(peers[1])
	var lea := peer_id(peers[2])
	var on_board := bring_on_board(peers, 1)
	put_in_slot(peers, "Scrap10", 1, 0)
	put_in_slot(peers, "Scrap11", jonas, 0)
	put_in_slot(peers, "Scrap12", jonas, 1)
	place(peers, 1, SHIP + Vector3(2.0, 0.0, 0.0), 0.0)
	var index := door_of_the_start_room(peers[0])
	place(peers, jonas, in_front_of(peers[0], index, 1, 0.6), 0.0)
	place(peers, lea, Vector3(2.0, 0.0, 2.0), 0.0)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return door_state(peer, index) != 0), "Jonas stands in an open door, Lea in the first room, Mia on board")
	var old_seed := int(facility_of(peers[0]).get("layout_seed"))
	await end_the_day(peers)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return int(run_of(peer).get("day")) == 2 and reads(peer, "Day") == "2"), "every game reads day 2")
	check(peers.all(func(peer: Dictionary) -> bool: return card_of(peer).visible and card_title_of(peer) == "DAY 2"), "the card covers every window")
	check(await wait_for(func() -> bool: return same_facility(peers)) and int(facility_of(peers[0]).get("layout_seed")) != old_seed, "a new facility, the same in every game, its doors with the same names (%s)" % door_names(peers[2]))
	check(await everyone(peers, func(peer: Dictionary) -> bool: return pieces(peer).size() == ROOMS * PER_ROOM + 2), "%d new pieces and the two on board" % (ROOMS * PER_ROOM))
	check(peers.all(func(peer: Dictionary) -> bool: return piece(peer, on_board[0]) != null and holder(peer, "Scrap10") == 1), "the piece on the floor of the ship and the one in Mia's slot stayed")
	check(peers.all(func(peer: Dictionary) -> bool: return piece(peer, "Scrap11") == null and piece(peer, "Scrap12") == null), "the two in Jonas's slots are lost")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return bodies(peer).all(func(id: String) -> bool: return is_on_board(body(peer, id.to_int()).global_position))), "everybody is on board, in every game")
	check(await wait_for(func() -> bool: return all_agree(peers)), "every game knows the same about every piece")
	place(peers, jonas, in_front_of(peers[0], door_of_the_start_room(peers[0]), 1, 0.6), 0.0)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return door_state(peer, door_of_the_start_room(peer)) != 0), "a door of the new facility opens in every game")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return not card_of(peer).visible, 6.0), "the card is gone again")
	await stop_peers()


func put_in_slot(peers: Array[Dictionary], name: String, id: int, slot: int) -> void:
	for peer: Dictionary in peers:
		piece(peer, name).set("slot", slot)
		piece(peer, name).set("holder", id)


func test_step_4_every_game_counts_the_same_time() -> void:
	print("step 4: the clock of every game, and a day of 6 seconds that ends by itself")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_4, names, [2], 6.0)
	var most := [0.0, 0.0]
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 13000:
		await process_frame
		if peers.all(func(peer: Dictionary) -> bool: return float(run_of(peer).get("time_left")) > 0.5 and float(run_of(peer).get("time_left")) < 5.0):
			for i: int in 2:
				most[i] = maxf(most[i], absf(float(run_of(peers[i + 1]).get("time_left")) - float(run_of(peers[0]).get("time_left"))))
	print("MEASURED step 4, the clocks against the host's: Jonas %.2f s, Lea (bad connection) %.2f s apart at most" % most)
	check(most[0] < 0.2 and most[1] < 1.5, "the clocks agree")
	check(int(run_of(peers[0]).get("day")) >= 3, "the days end by themselves (day %d)" % int(run_of(peers[0]).get("day")))
	check(await wait_for(func() -> bool: return same_facility(peers) and peers.all(func(peer: Dictionary) -> bool: return run_of(peer).get("day") == run_of(peers[0]).get("day"))), "and every game is on the same day")
	await stop_peers()


func test_step_5_the_quota_is_met() -> void:
	print("step 5: three days, and enough money")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_5, names, [2])
	run_of(peers[0]).set("money", 540)
	for day: int in [2, 3]:
		await end_the_day(peers)
		check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "%d of 3" % day and card_title_of(peer) == "DAY %d of 3" % day), "day %d of 3" % day)
		check(cards_read(peers, "DAY %d of 3, $540 of $500" % day), "the card of day %d has the money and the quota of now" % day)
	await end_the_day(peers)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "1 of 3" and reads(peer, "Quota") == "$750" and reads(peer, "Money") == "$40"), "the quota is paid: day 1, $750, and $40 are left, in every game")
	check(cards_read(peers, "QUOTA MET, $540 of $500"), "the card shows what the quota was met with, in every game")
	run_of(peers[0]).set("money", 750)
	for day: int in 3:
		await end_the_day(peers)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Quota") == "$1000" and reads(peer, "Money") == "$0"), "exactly the quota is enough")
	check(cards_read(peers, "QUOTA MET, $750 of $750"), "and the card of the second quota shows the second quota")
	await stop_peers()


func test_step_5_the_quota_is_missed_and_a_new_run_starts() -> void:
	print("step 5: one dollar short, game over, a new run")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_5, names, [2])
	run_of(peers[0]).set("money", 499)
	bring_on_board(peers, 2)
	put_in_slot(peers, "Scrap10", peer_id(peers[1]), 0)
	for day: int in 3:
		await end_the_day(peers)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return card_of(peer).visible and card_title_of(peer) == "QUOTA MISSED"), "every game reads QUOTA MISSED")
	check(cards_read(peers, "QUOTA MISSED, $499 of $500"), "and what was missing")
	await pause(4.0)
	check(peers.all(func(peer: Dictionary) -> bool: return card_of(peer).visible and pieces(peer).is_empty()), "it stays, and no scrap is left to sell")
	check(int(run_of(peers[0]).get("day")) == 3 and int(run_of(peers[0]).get("money")) == 499, "nothing goes on behind it")
	var button := func(peer: Dictionary) -> Button: return card_of(peer).get_node("Box/NewRun") as Button
	check(not button.call(peers[0]).disabled and button.call(peers[1]).disabled and button.call(peers[2]).disabled, "only Mia, the host, can press New run")
	main_of(peers[1]).call("new_run")
	await pause(0.5)
	check(bool(run_of(peers[0]).get("over")), "Jonas's game cannot start it")
	peers.append((await start_peers(STEP_5, 1))[-1])
	check(await join_late(peers, "Ben", false) and await wait_for(func() -> bool: return card_title_of(peers[3]) == "QUOTA MISSED"), "Ben joins now and reads it too")
	var before := bodies(peers[0])
	press(peers[0], "UI/Card/Box/NewRun")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "1 of 3" and reads(peer, "Quota") == "$500" and reads(peer, "Money") == "$0" and pieces(peer).size() == ROOMS * PER_ROOM), "a new run in every game: day 1, $500, $0, %d pieces" % (ROOMS * PER_ROOM))
	check(await wait_for(func() -> bool: return same_facility(peers) and all_agree(peers)), "the same facility and the same scrap")
	check(peers.all(func(peer: Dictionary) -> bool: return bodies(peer) == before), "and the same four bodies, nobody had to join again")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return not card_of(peer).visible, 6.0), "the card is gone")
	await stop_peers()


func test_step_5_a_late_joiner_has_day_quota_and_money() -> void:
	print("step 5: Ben joins on day 2 of the second quota")
	for bad: bool in [false, true]:
		var names: Array[String] = ["Mia", "Jonas"]
		var peers := await crew(STEP_5, names, [], 100.0)
		run_of(peers[0]).set("money", 560)
		for day: int in 4:
			await end_the_day(peers)
		await pause(10.0) # longer than any clock below may be off, so a joiner who gets the whole day instead of the rest is noticed
		peers.append((await start_peers(STEP_5, 1))[-1])
		check(await join_late(peers, "Ben", bad), "Ben is in the run%s" % (", on the bad connection" if bad else ""))
		check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "2 of 3" and reads(peer, "Quota") == "$750" and reads(peer, "Money") == "$60", 5.0), "all three read 2 of 3, $750 and $60")
		var apart := absf(float(run_of(peers[2]).get("time_left")) - float(run_of(peers[0]).get("time_left")))
		print("MEASURED step 5, a late joiner%s: his clock is %.2f s from the host's" % [" on the bad connection" if bad else "", apart])
		# A packet that gets lost while he joins is sent again after a wait that doubles: 0.27 to 1.87 s in 17 of 19 rounds, 4.2 s in the other two.
		check(apart < (6.0 if bad else 1.0), "his clock runs with the host's")
		check(await wait_for(func() -> bool: return same_facility(peers) and all_agree(peers)), "the facility of the day and its scrap")
		check(is_on_board(body(peers[2], peer_id(peers[2])).global_position), "he starts on board")
		await stop_peers()


func test_step_5_six_players_take_drop_and_sell_at_random() -> void:
	print("step 5: six players take, drop and sell at random for 25 seconds, two of them on the bad connection")
	seed(829)
	var names: Array[String] = ["Mia", "Jonas", "Lea", "Ben", "Zoe", "Finn"]
	var peers := await crew(STEP_5, names, [2, 4])
	var all_names: Array[String] = []
	for each: Node3D in pieces(peers[0]):
		all_names.append(String(each.name))
	var total := value_of(peers[0], all_names)
	var sales := 0
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 25000:
		var left := pieces(peers[0]).filter(func(each: Node3D) -> bool: return int(each.get("holder")) == 0 and is_on_board((each.get("spot") as Transform3D).origin))
		if left.size() < 2:
			if bring_on_board(peers, 4).is_empty():
				break
			continue
		for i: int in peers.size():
			if randf() < 0.08:
				stand_and_look(peers, peers[i], TERMINAL, PI + (i - 2.5) * 0.48, 1.9)
				(body(peers[i], peer_id(peers[i])).get_node("Head") as Node3D).rotation.x = -0.3
			else:
				stand_and_look(peers, peers[i], ((left.pick_random() as Node3D).get("spot") as Transform3D).origin, randf_range(-PI, PI), 1.2)
		await pause(0.15)
		var before := money_of(peers[0])
		await tap("interact" if randf() < 0.6 else "drop")
		sales += int(money_of(peers[0]) != before)
	await pause(2.5)
	var worth := 0
	for each: Node3D in pieces(peers[0]):
		worth += int(each.get("value"))
	print("MEASURED step 5, six players at random: $%d sold in %d sales, $%d left in %d pieces, $%d at the start" % [money_of(peers[0]), sales, worth, pieces(peers[0]).size(), total])
	check(money_of(peers[0]) > 0 and money_of(peers[0]) + worth == total, "no piece was paid twice, and none was lost")
	check(await wait_for(func() -> bool: return all_agree(peers) and peers.all(func(peer: Dictionary) -> bool: return money_of(peer) == money_of(peers[0]))), "every game knows the same pieces and the same money")
	await stop_peers()


func test_step_5_the_host_leaves_and_a_new_game_starts() -> void:
	print("step 5: the host leaves on day 2, Jonas starts a game of his own")
	var names: Array[String] = ["Mia", "Jonas", "Lea"]
	var peers := await crew(STEP_5, names, [], 600.0)
	run_of(peers[0]).set("money", 80)
	await end_the_day(peers)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "2 of 3" and reads(peer, "Money") == "$80"), "day 2, $80")
	for peer: Dictionary in peers.slice(1):
		run_of(peer).set("time_left", 1.0) # a clock that would run out in the menu
	await close_window(peers[0])
	peers.remove_at(0)
	check(await everyone(peers, func(peer: Dictionary) -> bool: return status_of(peer) == "The host left the game."), "Jonas and Lea read that the host left")
	await pause(1.5)
	check(peers.all(func(peer: Dictionary) -> bool: return not card_of(peer).visible and not (main_of(peer).get_node("UI/Run") as Control).visible), "no card and no numbers over the menu")
	var other: Array[String] = ["Jonas", "Lea"]
	check(await start_the_run(peers, other), "Jonas hosts the next game, Lea joins")
	check(await everyone(peers, func(peer: Dictionary) -> bool: return reads(peer, "Day") == "1 of 3" and reads(peer, "Money") == "$0" and pieces(peer).size() == ROOMS * PER_ROOM), "day 1, $0, new scrap")
	await stop_peers()
