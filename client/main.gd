extends Control

const Courtyard = preload("res://courtyard.gd")
const Palette = preload("res://ink_theme.gd")
const GameConnection = preload("res://game_connection.gd")
const STAGES := ["untrained", "taught", "qualified", "permit_issued", "tomb_verified"]
const STEPS := ["向教习请教", "完成三式试练", "向教习请取试帖", "完成院内切磋"]
const NPC_NAMES := {"instructor": "全真教习"}
const GUIDE := {
	"instructor": "初来终南山？往前走，到我身边，我先教你三式。"
}
const ERRORS := {
	"connection_lost": "连接中断。可以重新连接并恢复档案。",
	"busy": "山门事务繁忙，请稍后重试。",
	"request_timeout": "尚未收到结果。可重试同一请求或同步进度。",
	"invalid_token": "此档案在当前服务器上找不到。可开立新档案。",
	"training_required": "请先回练武坪向教习请教。",
	"invalid_moves": "顺序有误。按左、右、确认的顺序重试。",
	"invalid_permit": "试帖未通过查验。可同步进度后重试。",
	"trial_not_qualified": "先完成练武坪的试练，再请取试帖。",
	"tool_forbidden": "试帖由练武坪的教习发放。"
}

var connection := GameConnection.new()
var place := "instructor"
var stage := -1
var permit := ""
var busy := false
var connected := false
var invalid_profile := false
var test_mode := false
var profile_path := "user://guest.token"
var pending := {}
var moves: Array[String] = []
var conversations := {}
var status_text: Label
var feedback_text: Label
var location_text: Label
var yard: Control
var arena_hint: Label
var duel_panel: VBoxContainer
var your_health: ProgressBar
var foe_health: ProgressBar
var energy: ProgressBar
var duel_note: Label
var leave_button: Button
var duel_complete := false
var role_nearby := ""
var rows: Array[Label] = []
var action: Button
var sync_button: Button
var practice_box: HBoxContainer
var move_text: Label
var submit_moves: Button
var dialogue_scroll: ScrollContainer
var dialogue: VBoxContainer
var input: LineEdit
var send_button: Button
var fallback_text: Label
var npc_text: Label
var serif: Font


func _ready() -> void:
	get_window().title = "终南山 · 全真教内院"
	var probe := false
	var smoke := false
	var resume_smoke := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--probe="):
			connection.port = arg.trim_prefix("--probe=").to_int()
			probe = true
		elif arg.begins_with("--quest-smoke="):
			connection.port = arg.trim_prefix("--quest-smoke=").to_int()
			smoke = true
		elif arg.begins_with("--resume-smoke="):
			connection.port = arg.trim_prefix("--resume-smoke=").to_int()
			resume_smoke = true
		elif arg.begins_with("--test-profile="):
			profile_path = arg.trim_prefix("--test-profile=")
	test_mode = probe or smoke or resume_smoke or OS.get_cmdline_user_args().has("--review")
	add_child(connection)
	build_ui()
	if probe:
		run_probe.call_deferred()
	elif smoke:
		run_quest_smoke.call_deferred()
	elif resume_smoke:
		run_resume_smoke.call_deferred()
	elif OS.get_cmdline_user_args().has("--review"):
		run_review.call_deferred()
	else:
		if FileAccess.file_exists(profile_path):
			connection.profile_token = FileAccess.get_file_as_string(profile_path).strip_edges()
		sync_profile.call_deferred()


func label(content: String, points: int, color: Color = Palette.INK, heading := false) -> Label:
	var node := Label.new()
	node.text = content
	node.add_theme_color_override("font_color", color)
	node.add_theme_font_size_override("font_size", points)
	if heading:
		node.add_theme_font_override("font", serif)
	return node


func button(content: String, handler: Callable) -> Button:
	var node := Button.new()
	node.text = content
	node.custom_minimum_size.y = 42
	node.pressed.connect(handler)
	return node


func panel(parent: Control, color: Color, edge: Color, padding: float) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", Palette.box(color, edge, padding))
	parent.add_child(node)
	return node


func column(parent: Control, separation: int) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	parent.add_child(node)
	return node


func line(parent: Control, color: Color) -> void:
	var node := ColorRect.new()
	node.color = color
	node.custom_minimum_size.y = 1
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)


func build_ui() -> void:
	theme = Palette.make_theme()
	serif = Palette.title_font()
	var backdrop := ColorRect.new()
	backdrop.color = Color("#e7decb")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	var root := column(margin, 14)

	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 12)
	root.add_child(header)
	var seal := panel(header, Palette.RED, Color.TRANSPARENT, 7)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seal.add_child(label("終南", 20, Palette.WHITE, true))
	header.add_child(label("终南山", 38, Palette.INK, true))
	header.add_child(label("全真教内院", 21, Palette.RED, true))
	var header_space := Control.new()
	header_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_space)
	status_text = label("正在连接山门…", 15, Palette.MUTED)
	status_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(status_text)
	sync_button = button("同步进度", sync_profile)
	header.add_child(sync_button)
	line(root, Palette.RULE)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)
	var left := column(body, 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	make_map(left)
	make_dialogue(left)
	make_journal(body)
	sync_button.focus_next = sync_button.get_path_to(action)
	npc_text.text = "全真教习"
	show_conversation()
	refresh()
	announce("正在连接山门…")


func make_map(parent: Control) -> void:
	var border := panel(parent, Color("#293630"), Color("#786954"), 3)
	border.size_flags_vertical = Control.SIZE_EXPAND_FILL
	border.custom_minimum_size.y = 285
	var layout := column(border, 0)
	yard = Courtyard.new()
	yard.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(yard)
	yard.nearby_changed.connect(on_nearby)
	yard.interacted.connect(interact_with)
	yard.match_changed.connect(update_duel)
	var banner := panel(layout, Palette.DARK, Color.TRANSPARENT, 7)
	arena_hint = label("WASD / 方向键  行走　·　E  交谈", 15, Palette.WHITE)
	banner.add_child(arena_hint)


func make_dialogue(parent: Control) -> void:
	var frame := panel(parent, Palette.DARK, Color("#48564b"), 13)
	frame.custom_minimum_size.y = 177
	var layout := column(frame, 7)
	var heading := HBoxContainer.new()
	layout.add_child(heading)
	npc_text = label("", 20, Palette.WHITE, true)
	npc_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(npc_text)
	fallback_text = label("", 13, Palette.GOLD)
	heading.add_child(fallback_text)
	line(layout, Color("#57645a"))
	dialogue_scroll = ScrollContainer.new()
	dialogue_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialogue_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dialogue_scroll.custom_minimum_size.y = 48
	layout.add_child(dialogue_scroll)
	dialogue = column(dialogue_scroll, 7)
	dialogue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var composer := HBoxContainer.new()
	composer.add_theme_constant_override("separation", 8)
	layout.add_child(composer)
	input = LineEdit.new()
	input.placeholder_text = "与此地人物交谈…"
	input.max_length = 512
	input.focus_entered.connect(update_yard_input)
	input.focus_exited.connect(update_yard_input)
	input.gui_input.connect(on_dialogue_input)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.text_submitted.connect(func(_value: String) -> void: send_dialogue())
	composer.add_child(input)
	send_button = button("发送", send_dialogue)
	send_button.custom_minimum_size.x = 74
	composer.add_child(send_button)


func make_journal(parent: Control) -> void:
	var frame := panel(parent, Palette.PAPER, Palette.RULE, 17)
	frame.custom_minimum_size.x = 304
	var layout := column(frame, 11)
	layout.add_child(label("行旅手札", 29, Palette.INK, true))
	location_text = label("", 15, Palette.MUTED)
	location_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(location_text)
	line(layout, Palette.RULE)
	for i in range(STEPS.size()):
		var row := label("", 17)
		row.custom_minimum_size.y = 38
		layout.add_child(row)
		rows.append(row)
	line(layout, Palette.RULE)
	move_text = label("", 14, Palette.MUTED)
	move_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(move_text)
	practice_box = HBoxContainer.new()
	practice_box.add_theme_constant_override("separation", 6)
	layout.add_child(practice_box)
	for spec in [["左", "left"], ["右", "right"], ["确认式", "confirm"], ["清空", "clear"]]:
		var key := button(spec[0], add_move.bind(spec[1]))
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		practice_box.add_child(key)
	submit_moves = button("提交试练", submit_practice)
	layout.add_child(submit_moves)
	duel_panel = column(layout, 5)
	your_health = meter(duel_panel, "你的体力", Color("#578069"))
	foe_health = meter(duel_panel, "对手体力", Color("#a3543e"))
	energy = meter(duel_panel, "你的气力", Color("#b18342"))
	duel_note = label("", 14, Palette.MUTED)
	duel_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	duel_panel.add_child(duel_note)
	leave_button = button("退出切磋", leave_sparring)
	duel_panel.add_child(leave_button)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(space)
	feedback_text = label("", 14, Palette.MUTED)
	feedback_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(feedback_text)
	action = button("", primary_action)
	Palette.color_button(action, Palette.RED, Color("#944432"), Palette.WHITE)
	action.custom_minimum_size.y = 48
	layout.add_child(action)


func meter(parent: Control, caption: String, color: Color) -> ProgressBar:
	var heading := label(caption, 14, Palette.MUTED)
	parent.add_child(heading)
	var progress := ProgressBar.new()
	progress.show_percentage = false
	progress.custom_minimum_size.y = 9
	progress.add_theme_stylebox_override("background", Palette.box(Color("#ded4c1")))
	progress.add_theme_stylebox_override("fill", Palette.box(color))
	parent.add_child(progress)
	return progress


func on_dialogue_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		input.release_focus()
		input.accept_event()


func update_yard_input() -> void:
	yard.input_blocked = input.has_focus()


func on_nearby(role: String) -> void:
	role_nearby = role
	if role == "instructor":
		arena_hint.text = "E  与全真教习交谈"
	elif role == "disciple":
		arena_hint.text = "E  与陪练弟子交谈"
	else:
		arena_hint.text = "WASD / 方向键  行走　·　E  交谈"
	refresh()


func interact_with(role: String) -> void:
	if busy:
		return
	match role:
		"instructor":
			if stage in [0, 2] and connected and pending.is_empty():
				primary_action()
			elif connected:
				input.grab_focus()
		"disciple":
			if stage >= 3 and pending.is_empty():
				start_sparring()
			else:
				announce("弟子正在等你向教习领帖。")


func start_sparring() -> void:
	input.release_focus()
	yard.start_duel()


func leave_sparring() -> void:
	yard.leave_duel()


func update_duel() -> void:
	if yard.duel.state == "won":
		duel_complete = true
	your_health.value = yard.duel.player_hp
	foe_health.value = yard.duel.opponent_hp
	energy.value = yard.duel.stamina
	var phase: String = yard.duel.opponent_phase
	match yard.duel.state:
		"active":
			arena_hint.text = "J  出招　·　K  格挡　·　空格  闪避　·　Esc  退出"
			var feedback := {"hit": "命中", "miss": "落空，试着靠近对手", "blocked": "格挡成功",
				"evaded": "闪避成功", "hurt": "被击中", "tired": "气力不足", "opponent_miss": "避开了对手"}
			duel_note.text = "对手正在蓄势" if phase == "windup" else feedback.get(yard.event_text,
				"对手正在回气" if phase == "recover" else "对手正在靠近")
		"won":
			duel_note.text = "对练获胜。"
			arena_hint.text = "对练结束，可再次挑战。"
		"lost":
			duel_note.text = "对练落败。"
			arena_hint.text = "对练结束，可重试。"
		_:
			on_nearby(role_nearby)
	refresh()


func refresh() -> void:
	var fighting: bool = yard.duel.state == "active"
	var ended: bool = yard.duel.state in ["won", "lost"]
	location_text.text = "所在地点  全真教 · 内院"
	for i in range(rows.size()):
		var done := duel_complete if i == 3 else stage > i
		var current := stage >= 3 if i == 3 else stage == i
		var state := "已完成" if done else ("当前" if current else ("待同步" if stage < 0 else "待完成"))
		rows[i].text = "%s  ·  %s" % [STEPS[i], state]
		rows[i].add_theme_color_override("font_color", Palette.RED if current and not done else Palette.MUTED)
	sync_button.text = "新建档案" if invalid_profile else ("同步进度" if connected else "重新连接")
	sync_button.disabled = busy or fighting
	var practicing := stage == 1 and not fighting
	practice_box.visible = practicing
	submit_moves.visible = practicing
	submit_moves.disabled = busy or not connected or moves.size() != 3 or role_nearby != "instructor"
	for key in practice_box.get_children():
		key.disabled = busy or role_nearby != "instructor"
	move_text.visible = practicing
	if practicing:
		var names := {"left": "左", "right": "右", "confirm": "确认"}
		var shown := PackedStringArray()
		for move in moves:
			shown.append(names[move])
		move_text.text = "走近教习，按左 → 右 → 确认\n已选：" + ("请选择三式" if shown.is_empty() else " → ".join(shown))
	duel_panel.visible = fighting or ended
	var can_chat := connected and not busy and pending.is_empty() and role_nearby == "instructor" and not fighting
	input.editable = can_chat
	input.placeholder_text = "与全真教习交谈…" if can_chat else "走近全真教习即可交谈"
	send_button.disabled = not can_chat
	action.disabled = busy or fighting
	action.visible = not fighting and (not practicing or not pending.is_empty())
	if fighting:
		return
	if invalid_profile:
		action.text = "开立新档案"
	elif not pending.is_empty():
		action.text = "重试上次请求"
	elif not connected:
		action.text = "连接山门"
	elif ended:
		action.text = "再切磋一场"
	elif stage == 0 or stage == 2:
		action.text = "走近全真教习" if role_nearby != "instructor" else (
			"向教习请教" if stage == 0 else "向教习请取试帖")
		action.disabled = action.disabled or role_nearby != "instructor"
	elif stage >= 3:
		action.text = "开始切磋" if role_nearby == "disciple" else "走向陪练弟子"
		action.disabled = action.disabled or role_nearby != "disciple"


func announce(text: String) -> void:
	status_text.text = "山门已连接" if connected else "山门未连接"
	if text.begins_with("正在"):
		status_text.text = text
	feedback_text.text = "" if text == "山门已连接" or text.begins_with("正在") else text
	feedback_text.visible = not feedback_text.text.is_empty()


func show_conversation() -> void:
	for child in dialogue.get_children():
		dialogue.remove_child(child)
		child.queue_free()
	var history: Array = conversations.get(place, [])
	if history.is_empty():
		add_dialogue_line(NPC_NAMES[place], GUIDE[place], false)
	else:
		for entry in history:
			add_dialogue_line(entry["speaker"], entry["text"], entry["player"])
	fallback_text.text = "备用答复" if not history.is_empty() and history.back().get("degraded", false) else ""
	scroll_to_latest.call_deferred()


func scroll_to_latest() -> void:
	dialogue_scroll.scroll_vertical = int(dialogue_scroll.get_v_scroll_bar().max_value)


func add_dialogue_line(speaker: String, text: String, player: bool) -> void:
	var node := label(speaker + "  " + text, 16, Palette.GOLD if player else Palette.WHITE)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue.add_child(node)


func append_dialogue(npc: String, speaker: String, text: String, player: bool, degraded := false) -> void:
	var history: Array = conversations.get(npc, [])
	history.append({"speaker": speaker, "text": text, "player": player, "degraded": degraded})
	if history.size() > 24:
		history.pop_front()
	conversations[npc] = history
	if npc == place:
		show_conversation()


func update_snapshot(answer: Dictionary) -> void:
	var received := STAGES.find(answer.get("stage", ""))
	if received >= stage and received >= 0:
		stage = received
		if answer.has("permit"):
			permit = answer["permit"]


func sync_profile() -> void:
	if busy:
		return
	if invalid_profile:
		connection.profile_token = ""
		connection.close()
		stage = -1
		permit = ""
		pending.clear()
		conversations.clear()
		moves.clear()
		show_conversation()
		invalid_profile = false
	busy = true
	announce("正在读取档案…")
	refresh()
	var answer := await connection.bind_profile()
	var saved := true
	if answer.get("ok", false):
		saved = save_profile()
		answer = await connection.request("status", {}, connection.new_id())
	connected = answer.get("ok", false)
	invalid_profile = answer.get("error") == "invalid_token"
	if connected:
		update_snapshot(answer)
		announce("山门已连接")
	else:
		announce(error_text(answer))
	if not saved and answer.get("ok", false):
		announce("档案凭证保存失败。请保留窗口并检查本机存储。")
	busy = false
	refresh()


func save_profile() -> bool:
	return test_mode or write_profile()


func write_profile() -> bool:
	var file := FileAccess.open(profile_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(connection.profile_token)
	file.flush()
	return file.get_error() == OK


func error_text(answer: Dictionary) -> String:
	return ERRORS.get(answer.get("error", ""), "请求未完成，请同步进度后重试。")


func primary_action() -> void:
	if invalid_profile:
		sync_profile()
	elif not pending.is_empty():
		retry_pending()
	elif not connected:
		sync_profile()
	elif yard.duel.state in ["won", "lost"]:
		start_sparring()
	elif role_nearby == "instructor" and stage == 0:
		begin_request("learn", {})
	elif role_nearby == "instructor" and stage == 2:
		queue_chat("请给我试帖。")
	elif role_nearby == "disciple" and stage >= 3:
		start_sparring()


func add_move(move: String) -> void:
	if move == "clear":
		moves.clear()
	elif moves.size() < 3:
		moves.append(move)
	refresh()


func submit_practice() -> void:
	if not busy and pending.is_empty() and moves.size() == 3 and role_nearby == "instructor":
		begin_request("practice", {"moves": moves.duplicate()})


func send_dialogue() -> void:
	var text := input.text.strip_edges()
	if not connected or busy or role_nearby != "instructor" or not pending.is_empty() or text.is_empty():
		return
	if text.to_utf8_buffer().size() > 512:
		announce("消息超过 512 字节，请缩短后发送。")
		return
	input.clear()
	input.release_focus()
	queue_chat(text)


func queue_chat(text: String) -> void:
	append_dialogue(place, "你", text, true)
	begin_request("chat", {"npc": place, "message": text})


func begin_request(op: String, fields: Dictionary) -> void:
	if busy or not pending.is_empty():
		return
	pending = {"op": op, "fields": fields, "id": connection.new_id()}
	retry_pending()


func retry_pending() -> void:
	if busy or pending.is_empty():
		return
	busy = true
	announce("正在办理…")
	refresh()
	var request := pending
	var answer := await connection.bind_profile()
	var saved := true
	if answer.get("ok", false):
		saved = save_profile()
		answer = await connection.request(request["op"], request["fields"], request["id"])
	var error: String = answer.get("error", "")
	connected = error != "connection_lost" and error != "invalid_token"
	invalid_profile = error == "invalid_token"
	if answer.get("ok", false):
		update_snapshot(answer)
		on_success(request, answer)
		pending = {}
	elif error in ["connection_lost", "request_timeout", "busy"]:
		announce(error_text(answer))
	else:
		announce(error_text(answer))
		pending = {}
	if not saved and answer.get("ok", false):
		announce("档案凭证保存失败。请保留窗口并检查本机存储。")
	busy = false
	refresh()


func on_success(request: Dictionary, answer: Dictionary) -> void:
	match request["op"]:
		"learn":
			announce("已受教，可开始试练")
			append_dialogue("instructor", NPC_NAMES["instructor"], "记住次序：左、右、确认。", false)
		"practice":
			moves.clear()
			announce("试练合格")
		"chat":
			var npc: String = request["fields"]["npc"]
			append_dialogue(npc, NPC_NAMES[npc], answer.get("reply", ""), false, answer.get("degraded", false))
			var tool: Dictionary = answer.get("tool_result", {})
			if not tool.is_empty() and not tool.get("ok", false):
				announce(error_text(tool))
			else:
				announce("已取得试帖，去右侧找陪练弟子。" if answer.has("permit") else "山门已连接")


func run_probe() -> void:
	if await connection.open():
		var answer := await connection.request("ping", {}, connection.new_id())
		if answer.get("ok") and answer.get("stored"):
			print("连接通过。教习回话：%s 记录已落库。" % answer.get("agent"))
			get_tree().quit(0)
			return
	push_error("探活失败")
	get_tree().quit(1)


func run_quest_smoke() -> void:
	await sync_profile()
	if not connected or stage != 0:
		fail_test("建立空档案")
		return
	if not role_nearby.is_empty():
		fail_test("起点在教习的交谈范围之外")
		return
	var start: Vector2 = yard.player.position
	await walk_for("walk_up", 16)
	if yard.player.position.y >= start.y - 48 or role_nearby != "instructor":
		fail_test("使用真实输入走近教习")
		return
	press_yard_key(KEY_E)
	await wait_for_request()
	if stage != 1:
		fail_test("受教")
		return
	for i in [1, 0, 2]:
		practice_box.get_child(i).pressed.emit()
	submit_moves.pressed.emit()
	await wait_for_request()
	if stage != 1 or not feedback_text.text.contains("顺序有误"):
		fail_test("错误顺序提示")
		return
	practice_box.get_child(3).pressed.emit()
	for i in [0, 1, 2]:
		practice_box.get_child(i).pressed.emit()
	submit_moves.pressed.emit()
	await wait_for_request()
	if stage != 2:
		fail_test("试练")
		return
	input.text = "请问现在练得怎样？"
	input.text_submitted.emit(input.text)
	await wait_for_request()
	var instructor_history: Array = conversations.get("instructor", [])
	if instructor_history.is_empty() or not str(instructor_history.back()["text"]).contains("进度"):
		fail_test("NPC 对话和进度工具")
		return
	press_yard_key(KEY_E)
	await wait_for_request()
	if stage != 3 or permit.is_empty():
		fail_test("请帖")
		return
	await walk_for("walk_right", 94)
	await walk_for("walk_up", 9)
	if role_nearby != "disciple":
		fail_test("走到陪练弟子")
		return
	press_yard_key(KEY_E)
	if yard.duel.state != "active":
		fail_test("开始对练")
		return
	# First stand still to verify the losing path, then land strikes in range.
	for frame in 720:
		if yard.duel.state != "active":
			break
		await get_tree().physics_frame
	if yard.duel.state != "lost":
		fail_test("完整对练落败")
		return
	action.pressed.emit()
	if yard.duel.state != "active" or yard.duel.player_hp != 100:
		fail_test("落败后重试重置体力")
		return
	for frame in 420:
		if yard.duel.state != "active":
			break
		if yard.player.position.distance_to(yard.disciple.position) <= 76.0 and yard.duel.player_cooldown <= 0.0:
			press_yard_key(KEY_J)
		await get_tree().physics_frame
	if yard.duel.state != "won" or not duel_complete:
		fail_test("完整对练获胜")
		return
	action.pressed.emit()
	press_yard_key(KEY_ESCAPE)
	if yard.duel.state != "idle":
		fail_test("退出对练")
		return
	await walk_for("walk_right", 100)
	if yard.player.position.x < 910.0 or yard.player.position.x > 916.0:
		fail_test("院墙碰撞")
		return
	connection.close()
	stage = -1
	permit = ""
	await sync_profile()
	if not connected or stage != 3 or permit.is_empty():
		fail_test("恢复档案")
		return
	if profile_path != "user://guest.token" and not write_profile():
		fail_test("保存测试档案")
		return
	print("PASS: Godot 院内移动、墙面碰撞、受教、试练、请帖、对练胜负、重试、退出和重连")
	get_tree().quit(0)


func press_yard_key(key_code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key_code
	event.pressed = true
	get_viewport().push_input(event, true)


func walk_for(binding: String, ticks: int) -> void:
	Input.action_press(binding)
	for i in ticks:
		await get_tree().physics_frame
	Input.action_release(binding)
	await get_tree().physics_frame


func run_resume_smoke() -> void:
	if profile_path == "user://guest.token" or not FileAccess.file_exists(profile_path):
		fail_test("读取隔离测试凭证")
		return
	var token := FileAccess.get_file_as_string(profile_path).strip_edges()
	if token.is_empty():
		fail_test("测试凭证为空")
		return
	connection.profile_token = token
	await sync_profile()
	if not connected or stage < 3 or permit.is_empty() or connection.profile_token != token:
		fail_test("双进程重启后从 SQLite 恢复任务")
		return
	print("PASS: Godot 和服务均重启，已从 SQLite 恢复试帖进度")
	get_tree().quit(0)


func wait_for_request() -> void:
	while busy:
		await get_tree().process_frame


func fail_test(where: String) -> void:
	push_error("客户端联调失败：" + where)
	get_tree().quit(1)


func run_review() -> void:
	var screenshot := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			screenshot = arg.trim_prefix("--capture=")
	connected = true
	stage = 0
	announce("山门已连接")
	if OS.get_cmdline_user_args().has("--duel-preview"):
		stage = 3
		start_sparring()
	refresh()
	if not screenshot.is_empty():
		await get_tree().process_frame
		for i in 4:
			await RenderingServer.frame_post_draw
		var save_error := get_viewport().get_texture().get_image().save_png(screenshot)
		get_tree().quit(0 if save_error == OK else 1)
