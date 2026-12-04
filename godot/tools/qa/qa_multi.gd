class_name QaMulti
extends RefCounted
## QA scenario: real multiplayer on one PC (networking.md, ui.md §2.4, §2.8).
## Three windowed instances started by tools/qa/run_qa.py `mp`:
##   mp_host       New world (Co-op valley or Rival gods, LAN announce on, no
##                 UPnP), builds, watches the others join, toggles a permission
##                 in the lobby, saves and leaves when the others are done.
##   mp_client     Join game -> On your network -> Join; builds, chats with a
##                 villager (answered through the host), casts a miracle,
##                 checks the permission change, renders the replica.
##   mp_join_late  joins mid-game by Direct connect (127.0.0.1:port).
##   mp_dedicated_client  joins a dedicated server (`run_qa.py mp_dedicated`).
## The instances meet through marker files in `sync=<dir>`.

var d: QaDriver
var sync_dir := ""
var mode := "coop"
var port := 24790


func _init(driver: QaDriver) -> void:
	d = driver
	sync_dir = d.opt("sync", d.out_dir.path_join("..").path_join("sync"))
	DirAccess.make_dir_recursive_absolute(sync_dir)
	mode = d.opt("mode", "coop")
	port = int(d.opt("port", "24790"))


func mark(name: String) -> void:
	var f := FileAccess.open(sync_dir.path_join(name), FileAccess.WRITE)
	if f != null:
		f.store_string(str(Time.get_unix_time_from_system()))
		f.close()
	d.note("marker %s" % name)


func marked(name: String) -> bool:
	return FileAccess.file_exists(sync_dir.path_join(name))


func wait_mark(name: String, timeout_s: float) -> bool:
	return await d.until(func() -> bool: return marked(name), timeout_s, "marker " + name)


func net() -> Node:
	return d.net()


func session() -> Node:
	return d.get_node_or_null("/root/Session")


func player_count() -> int:
	var s := session()
	if s == null:
		return 0
	var n := 0
	var ps: Dictionary = s.get("players")
	for id in ps:
		if bool((ps[id] as Dictionary).get("connected", false)):
			n += 1
	return n


func run(which: String) -> void:
	match which:
		"mp_host":
			await host()
		"mp_client":
			await client("lan", "Client")
		"mp_join_late":
			await late()
		"mp_dedicated_client":
			await client("direct", "Visitor")


# --- host ------------------------------------------------------------------------------------

func host() -> void:
	var s := d.get_node("/root/Settings")
	s.set("player_name", "Host")
	if not await d.to_menu():
		return
	var size := 384 if mode == "rivals" else 192
	if not await d.new_world(mode, size, "wagon", "normal"):
		return
	d.set_stage("host waiting")
	var u := d.ui()
	if u.tutorial.active:
		await d.click_text("Skip tutorial", u.tutorial)
	if not bool(net().call("is_host")):
		d.issue("not hosting after New world (%s)" % mode)
		return
	d.note("hosting on port %d" % int(net().get("active_port")))
	mark("host_ready")
	var t := d.my_town()
	var sid := await d.place("cottage", t.center + Vector2i(6, -4))
	if sid == 0:
		d.issue("host could not place a cottage")
	var g := d.game()
	if bool(g.get("waiting")):
		d.note("the world waits for players (tick %d)" % d.world().tick)
		await d.shot("host_waiting_banner")
	if not await d.until(func() -> bool: return player_count() >= 2, 120.0, "client joined"):
		return
	await d.seconds(2.0)
	await d.shot("host_client_joined")
	# Start from the banner (MP-START), then a synced pause.
	d.set_stage("host starts")
	if bool(g.get("waiting")):
		var tick0 := d.world().tick
		await _clear_tips()
		await d.click_text("Start", u.session_banner)
		await d.seconds(3.0)
		if bool(g.get("waiting")) or d.world().tick == tick0:
			d.issue("Start did not set the world running (waiting %s, tick %d)" % [g.get("waiting"), d.world().tick])
	else:
		d.issue("a new multiplayer world did not wait for players")
	await d.key(KEY_2)
	mark("started")
	await wait_mark("client_saw_running", 60.0)
	await d.key(KEY_SPACE)
	await d.seconds(1.0)
	mark("host_paused")
	await d.shot("host_paused_banner")
	await wait_mark("client_saw_pause", 60.0)
	await _clear_tips()
	await d.click_text("Continue", u.session_banner)
	await d.seconds(1.0)
	if int(g.get("speed")) == 0:
		d.issue("Continue on the banner did not resume")
	mark("host_resumed")
	await wait_mark("client_built", 180.0)
	await d.seconds(2.0)
	_note_structures("host after the client built")
	await d.key(KEY_HOME)
	await d.seconds(1.0)
	await d.shot("host_sees_client_blueprint")
	# Lobby: players, permissions. Take the client's build right away.
	d.set_stage("host lobby")
	await d.key(KEY_ESCAPE)
	if await d.until(func() -> bool: return d.top_screen() is PauseMenu, 3.0, "pause menu"):
		await _settle_dialog()
		await d.click_text("Players")
		if await d.until(func() -> bool: return d.top_screen() is LobbyPanel, 3.0, "lobby"):
			await d.seconds(0.5)
			await d.shot("host_lobby")
			var cid := _other_player()
			var lobby := d.top_screen()
			var build_check := _perm_check(lobby, str(session().call("player_name", cid)), "Build")
			if build_check == null:
				d.issue("no Build permission switch for the client in the lobby")
			elif build_check.button_pressed:
				await d.click(build_check, "client Build permission off")
			await d.frames(5)
			var perms: Dictionary = ((session().get("players") as Dictionary).get(cid, {}) as Dictionary).get("perms", {})
			if bool(perms.get("build", true)):
				d.issue("client build permission still on after the lobby switch: %s" % perms)
			mark("perm_off")
			await d.shot("host_lobby_perm_off")
			await d.key(KEY_ESCAPE)
			await d.key(KEY_ESCAPE)
	await wait_mark("client_perm_checked", 120.0)
	# Give it back.
	var cid2 := _other_player()
	if cid2 != 0:
		net().call("set_permission", cid2, "build", true)
	mark("perm_on")
	d.set_stage("host late joiner")
	await d.until(func() -> bool: return player_count() >= 3, 180.0, "third player joined")
	await d.seconds(3.0)
	await d.shot("host_three_players")
	await wait_mark("late_done", 240.0)
	await wait_mark("client_done", 300.0)
	d.set_stage("host leaves")
	await d.seconds(2.0)
	_note_structures("host at the end")
	mark("host_done")


func _other_player() -> int:
	var me := d.local_player()
	var ps: Dictionary = session().get("players")
	for id in ps:
		if int(id) != me and bool((ps[id] as Dictionary).get("connected", false)):
			return int(id)
	return 0


## The permission switch `label` in the lobby card of the player `who`.
func _perm_check(lobby: Node, who: String, label: String) -> BaseButton:
	var card := _card_of(lobby, who)
	if card == null:
		return null
	var stack: Array[Node] = [card]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is BaseButton and n is Button and (n as Button).text == tr(label) and (n as Control).is_visible_in_tree():
			return n as BaseButton
		for c in n.get_children():
			stack.append(c)
	return null


func _card_of(n: Node, who: String) -> Node:
	if n is PanelContainer and _has_text(n, who):
		var inner := false
		for c in n.get_children():
			if _card_of(c, who) != null:
				inner = true
		if not inner:
			return n
	for c in n.get_children():
		var r := _card_of(c, who)
		if r != null:
			return r
	return null


static func _has_text(n: Node, text: String) -> bool:
	if n is Label and (n as Label).text.begins_with(text):
		return true
	for c in n.get_children():
		if _has_text(c, text):
			return true
	return false


func _note_structures(what: String) -> void:
	var w := d.world()
	if w == null:
		return
	var by: Dictionary = {}
	for sid in w.structures:
		var s: Structure = w.structures[sid]
		var owner := s.owner_player
		by[owner] = int(by.get(owner, 0)) + 1
	d.note("%s: %d structures, by player %s, tick %d, people %d" % [what, w.structures.size(), by, w.tick, w.people.size()])


# --- clients ----------------------------------------------------------------------------------

func client(how: String, name: String) -> void:
	d.get_node("/root/Settings").set("player_name", name)
	if how == "lan":
		await wait_mark("host_ready", 180.0)
	else:
		await d.seconds(2.0)
	if not await d.to_menu():
		return
	d.set_stage("join dialog")
	await d.click_text("Join game")
	if not await d.until(func() -> bool: return d.top_screen() is JoinDialog, 3.0, "join dialog"):
		return
	var dlg := d.top_screen() as JoinDialog
	dlg.name_edit.text = name
	if how == "lan":
		var seen := await d.until(func() -> bool:
			var games: Variant = net().get("lan_games")
			return games is Array and not (games as Array).is_empty() or games is Dictionary and not (games as Dictionary).is_empty(), 30.0, "LAN game listed")
		await d.seconds(1.0)
		await d.shot("join_lan_list")
		if seen:
			await d.click_text("Join", dlg)
		else:
			d.issue("LAN discovery found nothing; joining directly")
			dlg.address_edit.text = "127.0.0.1:%d" % port
			await d.click(dlg.connect_button, "Connect")
	else:
		dlg.address_edit.text = "127.0.0.1:%d" % port
		await d.click(dlg.connect_button, "Connect")
	d.set_stage("joining")
	await d.frames(10)
	await d.shot("joining")
	if not await d.until(d.hud_ready, 90.0, "game after joining"):
		return
	d.set_stage("client in game")
	await d.seconds(3.0)
	var u := d.ui()
	await _await_home()
	await _clock_sync()
	if u.tutorial.active:
		d.note("tutorial cards shown to the joining player (fresh co-op world)")
		await d.click_text("Skip tutorial", u.tutorial)
	if not bool(net().call("is_client")):
		d.issue("not a client after joining")
	var w := d.world()
	d.note("replica: tick %d, %d towns, %d people, %d structures, mode %s" % [w.tick, w.towns.size(), w.people.size(), w.structures.size(), w.mode])
	var v: Variant = d.app.get("valley")
	if v is Node:
		var people_view: Variant = (v as Node).get("people")
		if people_view is Node:
			d.note("valley people nodes: %d" % (people_view as Node).get_child_count())
	await d.key(KEY_HOME)
	await d.seconds(2.0)
	await d.shot("client_view")
	_check_badges()
	if how == "direct" and d.opt("scenario", "") == "mp_dedicated_client":
		await _dedicated_checks()
		return
	# Build in the shared town (co-op) or our own (rivals).
	d.set_stage("client builds")
	var t := d.my_town()
	if t == null:
		d.issue("client has no town to build in")
	else:
		if SimSetup.uses_own_towns(d.world()) and t.id != GameUiData.home_town(d.world(), d.local_player()):
			d.issue("the client's selected town is not their home (%s)" % t.name)
		var sid := await _place_wait("cottage", t.center + Vector2i(-6, 5))
		if sid == 0:
			d.issue("client could not place a cottage")
		await d.shot("client_blueprint")
	mark("client_built")
	await _trade_checks()
	# Chat with a villager: the host answers (AI or fallback).
	d.set_stage("client chat")
	var pid := _adult(d.world(), d.my_town())
	if pid != 0:
		u.select_person(pid, true)
		await d.seconds(1.0)
		if u.inspector._chat_input != null and u.inspector._chat_input.is_visible_in_tree():
			u.inspector._chat_input.text = "Hello from the other god!"
			u.inspector._send(pid)
			if await d.until(func() -> bool:
				var h: Array = d.ui().inspector._chat_history.get(pid, [])
				return not h.is_empty() and str(h[-1].get("reply", "")) != "", 40.0, "chat reply on a client"):
				var h: Array = u.inspector._chat_history.get(pid, [])
				d.note("client chat reply (%s): %s" % [h[-1].get("source", "?"), str(h[-1].get("reply", "")).left(80)])
		else:
			d.issue("no chat field for a villager on the client")
		await d.shot("client_chat")
		u.select("", 0)
	# A miracle through the host.
	d.set_stage("client miracle")
	var faith_before := SimFaith.pool(d.world(), d.local_player())
	d.note("client faith %.0f" % faith_before)
	if faith_before >= 10.0 and pid != 0:
		var p: Person = d.world().people.get(pid)
		if p != null:
			u.powers._cast(PowersPanel.def("heal"), {"kind": "person", "id": pid, "tile": Vector2i(p.pos.round())})
			await d.seconds(2.0)
			if SimFaith.pool(d.world(), d.local_player()) >= faith_before:
				d.issue("heal on a client did not spend faith (%.0f -> %.0f)" % [faith_before, SimFaith.pool(d.world(), d.local_player())])
	# Permission taken by the host: building must be refused with a reason.
	d.set_stage("client permission")
	if await wait_mark("perm_off", 180.0):
		await d.seconds(1.5)
		var before := _owned_count(d.world(), "cottage", d.local_player())
		var t2 := d.my_town()
		await d.place("cottage", t2.center + Vector2i(8, 8), 18, true)
		await d.seconds(2.0)
		# Only the client's own blueprints count: the host's world adds
		# structures meanwhile (tents of settlers, its own building).
		if _owned_count(d.world(), "cottage", d.local_player()) > before:
			d.issue("client built although the host took the Build permission")
		await d.shot("client_no_permission")
		mark("client_perm_checked")
	await wait_mark("perm_on", 60.0)
	d.set_stage("client plays on")
	await d.key(KEY_HOME)
	for h: Array in [[18.6, "dusk"], [22.5, "night"]]:
		d.set_hour(float(h[0]))
		await d.seconds(1.5)
		await d.shot("client_" + str(h[1]))
	d.set_hour(-1.0)
	await wait_mark("late_done", 300.0)
	await _leave()
	mark("client_done")
	await wait_mark("host_done", 120.0)


## Co-op (ui.md §11): the Trade window opens with K on a client, its tabs
## render, and a gift of food to another god's town leaves as a caravan the
## host simulates (when a road links the towns).
func _trade_checks() -> void:
	d.set_stage("client trade")
	var u := d.ui()
	await d.key(KEY_K)
	await d.seconds(1.0)
	if not u.trade.visible:
		d.issue("K did not open the Trade window on a client")
		return
	await d.shot("client_trade_offers")
	var w := d.world()
	var mine := u.trade.my_towns(w)
	var target := 0
	for tid in World.sorted_ids(w.towns):
		if not mine.has(int(tid)) and not mine.is_empty() and SimTrade.connected(w, w.towns[mine[0]], w.towns[tid]):
			target = int(tid)
			break
	if mine.is_empty() or target == 0:
		d.note("no road-linked town of another god yet: gift skipped (%d own towns)" % mine.size())
	else:
		u.trade.offer_from = mine[0]
		u.trade.offer_to = target
		u.trade.offer_give = "food"
		u.trade.offer_give_n = 5
		u.trade.offer_want = ""
		u.trade.offer_want_n = 0
		u.trade.show_tab(0)
		await d.frames(3)
		if not bool(u.trade.last_check.get("ok", false)):
			d.issue("gift refused on the replica: %s" % u.trade.last_check.get("reason", ""))
		else:
			var before := w.caravans.size()
			await d.click_text("Send gift", u.trade)
			if await d.until(func() -> bool:
				for c in d.world().caravans:
					if str(c.get("kind", "")) == "deal":
						return true
				return false, 20.0, "gift caravan on the road"):
				d.note("gift caravan replicated (%d -> %d caravans)" % [before, d.world().caravans.size()])
	for t in [2, 3, 4]:
		u.trade.show_tab(t)
		await d.seconds(0.6)
		await d.shot("client_trade_tab_%d" % t)
	await d.key(KEY_K)
	await d.seconds(0.5)
	if u.trade.visible:
		d.issue("K did not close the Trade window")


## MP-START: own towns (rivals, co-op "own town per player") come with the
## join; the HUD switches to the player's home once it arrives.
func _await_home() -> void:
	d.set_stage("home town")
	var w := d.world()
	var own := SimSetup.uses_own_towns(w)
	var me := d.local_player()
	if await d.until(func() -> bool: return GameUiData.home_town(d.world(), me) != 0, 60.0, "a home town"):
		var home := GameUiData.home_town(d.world(), me)
		var t: Town = d.world().towns[home]
		d.note("home town %s (founder %d, own-towns world %s)" % [t.name, t.founder_player, own])
		await d.until(func() -> bool: return d.ui().town_id == home, 10.0, "the HUD on the home town")
		await d.seconds(2.0)
		await d.shot("client_home_town")


## Host-controlled clock: waiting, running, "Paused by", speed buttons disabled.
func _clock_sync() -> void:
	d.set_stage("clock sync")
	var g := d.game()
	var u := d.ui()
	if bool(g.get("waiting")):
		await d.shot("client_waiting_banner")
	if d.opt("scenario", "") == "mp_dedicated_client":
		# --start-when=1: the server starts when the first player is in.
		await d.until(func() -> bool: return not bool(d.game().get("waiting")), 30.0, "the dedicated world running")
		return
	if await wait_mark("started", 120.0):
		await d.until(func() -> bool: return not bool(d.game().get("waiting")), 20.0, "the world running on the client")
		mark("client_saw_running")
	for s in u.hud_top._speed_btns:
		if not (u.hud_top._speed_btns[s] as Button).disabled:
			d.issue("speed button %d enabled on a client" % int(s))
			break
	if await wait_mark("host_paused", 120.0):
		if await d.until(func() -> bool: return int(d.game().get("speed")) == 0, 20.0, "the pause on the client"):
			await d.seconds(1.0)
			await d.shot("client_paused_banner")
			if u.session_banner.state() != "paused" or not u.session_banner.visible:
				d.issue("no 'Paused by' banner on the client")
		mark("client_saw_pause")
	if await wait_mark("host_resumed", 60.0):
		await d.until(func() -> bool: return int(d.game().get("speed")) > 0, 20.0, "the resume on the client")


## A rival god joins without a town: the world map opens, pick a free site.
func _found_rival_town() -> void:
	d.set_stage("rival founds a town")
	var u := d.ui()
	var w := d.world()
	if u.world_map.own_town(w) != 0:
		d.note("rival client already has a town")
		return
	await d.frames(10)
	if not u.world_map.visible:
		d.issue("the world map did not open for a rival god without a town")
		await d.key(KEY_M)
		await d.frames(10)
	await d.shot("rival_world_map")
	var site: Dictionary = {}
	for st in w.town_sites:
		var taken := false
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == int(st["id"]):
				taken = true
		if not taken:
			site = st
			break
	if site.is_empty():
		d.issue("no free site for the rival god")
		return
	var canvas: Control = u.world_map._canvas
	var local := u.world_map._to_map(w, Vector2(site["tile"]) + Vector2(0.5, 0.5))
	await d.mouse_click(d.to_window(canvas.get_global_transform_with_canvas() * local))
	await d.frames(10)
	var dlg: ConfirmationDialog = null
	for c in u.get_children():
		if c is ConfirmationDialog and (c as Window).visible:
			dlg = c
	if dlg == null:
		d.issue("no founding dialog for the rival god")
		return
	await d.shot("rival_found_dialog")
	dlg.get_ok_button().pressed.emit()
	if await d.until(func() -> bool: return d.ui().world_map.own_town(d.world()) != 0, 30.0, "the rival's own town"):
		await d.until(func() -> bool: return d.ui().town_id == d.ui().world_map.own_town(d.world()), 10.0, "HUD on the own town")
		await d.seconds(2.0)
		await d.shot("rival_own_town")


## Places through the UI and waits for the host's answer to come back.
func _place_wait(id: String, near: Vector2i) -> int:
	var w := d.world()
	var before := w.structures.size()
	var sid := await d.place(id, near)
	if sid == 0:
		await d.until(func() -> bool: return d.world().structures.size() > before, 10.0, "%s from the host" % id, true)
		for k in d.world().structures:
			var s: Structure = d.world().structures[k]
			if s.type == id and s.state != Structure.State.DONE:
				sid = int(k)
	return sid


func _adult(w: World, t: Town) -> int:
	if w == null or t == null:
		return 0
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and p.inside == 0:
			return pid
	return 0


func _check_badges() -> void:
	var u := d.ui()
	var chip: Variant = u.hud_top.get("_players_chip")
	if chip is Control and not (chip as Control).visible:
		d.issue("players chip hidden on a client")


func late() -> void:
	d.get_node("/root/Settings").set("player_name", "Latecomer")
	await wait_mark("client_built", 300.0)
	await client_direct_short()
	mark("late_done")


func client_direct_short() -> void:
	if not await d.to_menu():
		return
	await d.click_text("Join game")
	if not await d.until(func() -> bool: return d.top_screen() is JoinDialog, 3.0, "join dialog"):
		return
	var dlg := d.top_screen() as JoinDialog
	dlg.name_edit.text = "Latecomer"
	dlg.address_edit.text = "127.0.0.1:%d" % port
	await d.seconds(1.0)
	await d.shot("late_join_dialog")
	await d.click(dlg.connect_button, "Connect")
	if not await d.until(d.hud_ready, 90.0, "late joiner in game"):
		return
	d.set_stage("late in game")
	await d.seconds(3.0)
	await _await_home()
	var w := d.world()
	d.note("late replica: tick %d, %d structures, %d people" % [w.tick, w.structures.size(), w.people.size()])
	await d.key(KEY_HOME)
	await d.seconds(2.0)
	await d.shot("late_view")
	await d.seconds(10.0)
	await _leave()


func _dedicated_checks() -> void:
	d.set_stage("dedicated client")
	var t := d.my_town()
	if t != null:
		var sid := await _place_wait("cottage", t.center + Vector2i(5, 5))
		if sid == 0:
			d.issue("could not build on the dedicated server")
	await d.key(KEY_4)
	await d.seconds(20.0)
	await d.shot("dedicated_client_later")
	await d.key(KEY_ESCAPE)
	if d.top_screen() is PauseMenu:
		var p := d.top_screen() as PauseMenu
		if p.can_save:
			d.issue("a client may save the dedicated world")
		await d.shot("dedicated_client_pause")
		await d.key(KEY_ESCAPE)
	await _leave()


func _leave() -> void:
	d.set_stage("leave")
	await d.key(KEY_ESCAPE)
	if not await d.until(func() -> bool: return d.top_screen() is PauseMenu, 3.0, "pause menu"):
		return
	await _settle_dialog()
	# The pause menu grew a "Support the game" entry: click the menu's own
	# Leave button rather than searching by text.
	var pm := d.top_screen() as PauseMenu
	var leave: Control = pm.buttons.get("menu") if pm != null else null
	if leave != null:
		await d.click(leave, "Leave to main menu")
	else:
		await d.click_text("Leave to main menu")
	if not await d.until(func() -> bool: return not (d.top_screen() is PauseMenu), 3.0, "leave confirmation"):
		return
	if d.top_screen() is MainMenu:
		return
	await _settle_dialog()
	await d.click_text("Leave")
	await d.until(func() -> bool: return d.top_screen() is MainMenu, 10.0, "main menu after leaving")


## A contextual tip box can sit over the session banner: dismiss it ("Got it")
## like a player would before clicking the banner.
func _clear_tips() -> void:
	var u := d.ui()
	var tips: TutorialTips = u.tutorial.tips if u != null and u.tutorial != null else null
	if tips == null or not tips.is_visible_in_tree() or tips.current == "":
		return
	await d.click(tips.ok_button, "Got it (tip)")
	await d.frames(3)


## Shell dialogs open with a short scale tween; wait until it has settled so the
## click lands on the button's final position.
func _settle_dialog() -> void:
	await d.seconds(UiTokens.SLOW + 0.15)


## Structures of `type` placed by `player`.
static func _owned_count(w: World, type: String, player: int) -> int:
	var n := 0
	for sid in w.structures:
		var s: Structure = w.structures[sid]
		if s.type == type and s.owner_player == player:
			n += 1
	return n
