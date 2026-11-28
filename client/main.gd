extends Control

const Courtyard = preload("res://courtyard.gd")
const Palette = preload("res://ink_theme.gd")
const GameConnection = preload("res://game_connection.gd")
const STAGES := ["untrained", "taught", "qualified", "permit_issued", "tomb_verified"]
const STEPS := ["拜师学全真剑法", "完成三式试练", "向师父请取试帖", "与明远师兄切磋"]
const NPC_NAMES := {"instructor": "全真教习", "senior": "清和师兄", "disciple": "明远师兄",
	"keeper": "古墓守门人", "vendor": "茶铺掌柜", "trail": "山门外驿道"}
const GUIDE := {
	"instructor": "初来终南山？往前走，到我身边，我先教你全真剑法三式。",
	"senior": "看清招式再出剑。左起、右收、确认式，再练一遍，外功便多一分。",
	"disciple": "来练武坪试试剑。等我收招时靠近，再出手。",
	"keeper": "崖壁里那道石门通往旧石室。带了全真试帖的话，请到阶下给我看。",
	"vendor": "刚下山？喝碗热茶。沿街还有布铺和粮摊，西头接上山的路。",
	"trail": "下了山门石阶，左边沿松林去古墓，右边沿驿道下山入市。"
}
const LOCATION_NAMES := {"courtyard": "全真教内院", "trail": "山门外驿道",
	"tomb": "活死人墓入口", "market": "山下市街"}
const ROUTE_ACTIONS := {
	"gate_out": ["trail", "走出全真山门"],
	"gate_in": ["courtyard", "回全真教内院"],
	"tomb_path": ["tomb", "沿松林山径去古墓"],
	"market_path": ["market", "下山去市街"],
	"return_path": ["trail", "返回山门外驿道"]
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
	"tool_forbidden": "试帖由练武坪的教习发放。",
	"travel_locked": "出山先要取得试帖，并练到内力 30、外功 20。",
	"use_mountain_trail": "请从全真山门外的驿道往返。",
	"courtyard_required": "请回到全真教内院再练功。",
	"no_elixir": "行囊里的培元丹已用完。",
	"inner_full": "内力已满，培元丹留待以后。",
	"training_in_other_window": "此档案已在另一个窗口继续，请切换过去。"
}

var connection := GameConnection.new()
var place := "instructor"
var stage := -1
var permit := ""
var busy := false
var heartbeating := false
var live_growth := false
var growth := {}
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
var header_location: Label
var growth_text: Label
var gate_text: Label
var sit_button: Button
var elixir_button: Button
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
var training_status_button: Button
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
	get_window().title = "终南山 · 全真学艺"
	var probe := false
	var smoke := false
	var resume_smoke := false
	var training_smoke := false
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
		elif arg.begins_with("--training-smoke="):
			connection.port = arg.trim_prefix("--training-smoke=").to_int()
			training_smoke = true
		elif arg.begins_with("--test-profile="):
			profile_path = arg.trim_prefix("--test-profile=")
	test_mode = probe or smoke or resume_smoke or training_smoke or OS.get_cmdline_user_args().has("--review")
	live_growth = not test_mode or training_smoke
	add_child(connection)
	build_ui()
	if live_growth:
		var heartbeat := Timer.new()
		heartbeat.wait_time = 2.0
		heartbeat.autostart = true
		heartbeat.timeout.connect(sync_growth)
		add_child(heartbeat)
	if probe:
		run_probe.call_deferred()
	elif smoke:
		run_quest_smoke.call_deferred()
	elif resume_smoke:
		run_resume_smoke.call_deferred()
	elif training_smoke:
		run_training_smoke.call_deferred()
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
	header_location = label("全真教内院", 21, Palette.RED, true)
	header.add_child(header_location)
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
	yard.meditation_interrupted.connect(stop_meditating)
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
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	var layout := column(scroll, 8)
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var heading := HBoxContainer.new()
	layout.add_child(heading)
	var title := label("行旅手札", 25, Palette.INK, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(title)
	training_status_button = button("查看修习", request_training_status)
	training_status_button.name = "TrainingStatusButton"
	heading.add_child(training_status_button)
	location_text = label("", 15, Palette.MUTED)
	location_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(location_text)
	growth_text = label("", 17, Palette.INK, true)
	layout.add_child(growth_text)
	gate_text = label("", 14, Palette.MUTED)
	gate_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(gate_text)
	var cultivation := HBoxContainer.new()
	layout.add_child(cultivation)
	sit_button = button("打坐", toggle_meditation)
	elixir_button = button("服培元丹", use_elixir)
	for control in [sit_button, elixir_button]:
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cultivation.add_child(control)
	line(layout, Palette.RULE)
	for i in range(STEPS.size()):
		var row := label("", 17)
		row.custom_minimum_size.y = 27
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
	var prompts := {"instructor": "E  与师父交谈", "disciple": "E  与明远师兄切磋",
		"senior": "E  随清和师兄练剑",
		"visitor": "E  交谈"}
	arena_hint.text = "E  " + ROUTE_ACTIONS[role][1] if ROUTE_ACTIONS.has(role) else (
		prompts.get(role, "WASD / 方向键  行走　·　E  交互"))
	var conversations_by_role := {"instructor": "instructor", "disciple": "disciple", "senior": "senior",
		"visitor": "keeper" if yard.scene == "tomb" else "vendor"}
	var npc: String = conversations_by_role.get(role, place)
	if npc != place:
		set_conversation(npc)
	refresh()


func set_conversation(npc: String) -> void:
	place = npc
	npc_text.text = NPC_NAMES[npc]
	show_conversation()


func interact_with(role: String) -> void:
	if busy or not connected or not pending.is_empty():
		return
	if yard.meditating:
		stop_meditating()
		return
	if ROUTE_ACTIONS.has(role):
		try_travel(role)
		return
	match role:
		"instructor":
			if stage in [0, 2]:
				primary_action()
			elif stage != 1:
				input.grab_focus()
		"senior":
			announce("选左 → 右 → 确认式，再提交练剑。" if stage >= 1 else "先随师父学习全真剑法。")
		"disciple":
			if stage >= 3:
				start_sparring()
			else:
				announce("弟子正在等你向教习领帖。")
		"visitor":
			if yard.scene == "tomb":
				if stage == 3:
					begin_request("verify", {"permit": permit})
				else:
					input.grab_focus()
			else:
				announce("掌柜添了一碗热茶。沿市街西头可返回山门外。")


func try_travel(role: String) -> void:
	if role == "gate_out" and not growth.get("can_travel", false):
		announce(ERRORS["travel_locked"])
		return
	begin_request("travel", {"destination": ROUTE_ACTIONS[role][0]})


func set_meditation(enabled: bool) -> void:
	if not busy and connected and pending.is_empty() and yard.scene == "courtyard" and yard.duel.state != "active":
		input.release_focus()
		begin_request("meditate", {"enabled": enabled})


func toggle_meditation() -> void:
	set_meditation(not yard.meditating)


func stop_meditating() -> void:
	set_meditation(false)


func use_elixir() -> void:
	if connected and not busy and yard.duel.state != "active" and growth.get("elixirs", 0) > 0:
		begin_request("elixir", {})


func start_sparring() -> void:
	if yard.meditating or yard.scene != "courtyard":
		return
	input.release_focus()
	yard.duel.strike_bonus = mini(5, int(float(growth.get("outer", 0)) / 10.0))
	yard.duel.breath_bonus = minf(5.0, float(growth.get("inner", 0)) / 10.0)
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
	var home: bool = yard.scene == "courtyard"
	header_location.text = LOCATION_NAMES[yard.scene]
	location_text.text = "所在地点  " + LOCATION_NAMES[yard.scene]
	growth_text.text = "内力 —    外功 —    武力 —" if growth.is_empty() else (
		"内力 %d    外功 %d    武力 %d" % [growth["inner"], growth["outer"], growth["power"]])
	gate_text.text = ("左往古墓 · 右往市街 · 北回全真教" if yard.scene == "trail" else
		"由路标返回山门外驿道" if not home else
		"打坐中 · 移动可起身" if yard.meditating else
		"可从内院南侧山门出山" if growth.get("can_travel", false) else
		"出山需试帖、内力 %d、外功 %d" % [
			growth.get("inner_required", 30), growth.get("outer_required", 20)])
	sit_button.text = "起身" if yard.meditating else "打坐 · 三倍"
	sit_button.disabled = busy or not connected or not pending.is_empty()
	sit_button.visible = home and not fighting
	elixir_button.text = "培元丹 ×%d" % growth.get("elixirs", 0)
	elixir_button.disabled = (busy or not connected or not pending.is_empty()
		or growth.get("elixirs", 0) == 0 or growth.get("inner", 0) >= 100)
	elixir_button.visible = not fighting
	for i in range(rows.size()):
		var done := duel_complete if i == 3 else stage > i
		var current := stage >= 3 if i == 3 else stage == i
		var state := "已完成" if done else ("当前" if current else ("待同步" if stage < 0 else "待完成"))
		rows[i].text = "%s  ·  %s" % [STEPS[i], state]
		rows[i].add_theme_color_override("font_color", Palette.RED if current and not done else Palette.MUTED)
		rows[i].visible = home and not fighting
	sync_button.text = "新建档案" if invalid_profile else ("同步进度" if connected else "重新连接")
	sync_button.disabled = busy or fighting
	var practicing: bool = (home and stage >= 1 and not fighting and not ended and not yard.meditating
		and role_nearby in ["instructor", "senior"])
	practice_box.visible = practicing
	submit_moves.visible = practicing
	submit_moves.text = "提交试练" if stage == 1 else "练剑  ·  外功 +10"
	submit_moves.disabled = busy or not connected or not pending.is_empty() or moves.size() != 3
	for key in practice_box.get_children():
		key.disabled = busy
	move_text.visible = practicing
	if practicing:
		var names := {"left": "左", "right": "右", "confirm": "确认"}
		var shown := PackedStringArray()
		for move in moves:
			shown.append(names[move])
		move_text.text = "全真剑法  左 → 右 → 确认\n已选：" + ("请选择三式" if shown.is_empty() else " → ".join(shown))
	duel_panel.visible = fighting or ended
	var can_chat := can_send_dialogue()
	training_status_button.visible = home and role_nearby == "instructor" and not fighting
	training_status_button.disabled = not can_chat
	input.get_parent().visible = home or yard.scene == "tomb"
	input.editable = can_chat
	input.placeholder_text = "与%s交谈…" % NPC_NAMES[place] if can_chat else "走近师父或古墓守门人即可交谈"
	send_button.disabled = not can_chat
	action.disabled = busy or fighting
	action.visible = not fighting
	if fighting:
		return
	if invalid_profile:
		action.text = "开立新档案"
	elif not pending.is_empty():
		action.text = "重试上次请求"
	elif not connected:
		action.text = "连接山门"
	elif yard.meditating:
		action.text = "结束打坐"
	elif ended:
		action.text = "再切磋一场"
	elif ROUTE_ACTIONS.has(role_nearby):
		action.text = ROUTE_ACTIONS[role_nearby][1]
	elif role_nearby == "visitor":
		action.text = "与守门人交谈" if yard.scene == "tomb" else "在茶铺歇脚"
	elif not home:
		action.visible = false
	elif stage == 0 or stage == 2:
		action.text = "走近全真教习" if role_nearby != "instructor" else (
			"向教习请教" if stage == 0 else "向教习请取试帖")
		action.disabled = action.disabled or role_nearby != "instructor"
	elif stage == 1:
		action.text = "找师父或清和师兄练剑"
		action.visible = not practicing
		action.disabled = true
	elif stage >= 3:
		action.text = "开始切磋" if role_nearby == "disciple" else "走向陪练弟子"
		action.visible = not practicing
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
	if answer.has("growth"):
		growth = answer["growth"]
		yard.meditating = growth.get("meditating", false)
		var destination: String = growth.get("scene", "courtyard")
		if destination != yard.scene:
			input.release_focus()
			set_conversation({"courtyard": "instructor", "trail": "trail", "tomb": "keeper", "market": "vendor"}[destination])
			yard.show_scene(destination)


func sync_growth() -> void:
	if busy or heartbeating or not connected:
		return
	heartbeating = true
	var answer := await connection.request("growth", {}, connection.new_id())
	heartbeating = false
	if answer.get("ok"):
		update_snapshot(answer)
	elif answer.get("error") == "connection_lost":
		connected = false
		yard.meditating = false
		announce(error_text(answer))
	refresh()


func sync_profile() -> void:
	if busy:
		return
	busy = true
	while heartbeating:
		await get_tree().process_frame
	if invalid_profile:
		connection.profile_token = ""
		connection.close()
		stage = -1
		permit = ""
		pending.clear()
		conversations.clear()
		moves.clear()
		growth.clear()
		yard.meditating = false
		yard.show_scene("courtyard")
		set_conversation("instructor")
		invalid_profile = false
	announce("正在读取档案…")
	refresh()
	var answer := await connection.bind_profile()
	var saved := true
	if answer.get("ok", false):
		saved = save_profile()
		answer = await connection.request("status", {}, connection.new_id())
		if answer.get("ok", false):
			update_snapshot(answer)
			answer = await connection.request("growth", {}, connection.new_id())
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
	elif yard.meditating:
		stop_meditating()
	elif yard.duel.state in ["won", "lost"]:
		start_sparring()
	elif ROUTE_ACTIONS.has(role_nearby) or role_nearby == "visitor":
		interact_with(role_nearby)
	elif role_nearby == "instructor" and stage == 0:
		begin_request("learn", {})
	elif role_nearby == "instructor" and stage == 2:
		queue_chat("请给我试帖。", "request_trial_token")
	elif role_nearby == "disciple" and stage >= 3:
		start_sparring()


func add_move(move: String) -> void:
	if move == "clear":
		moves.clear()
	elif moves.size() < 3:
		moves.append(move)
	refresh()


func submit_practice() -> void:
	if not busy and connected and pending.is_empty() and not yard.meditating and moves.size() == 3 \
			and practice_box.visible and role_nearby in ["instructor", "senior"]:
		begin_request("practice", {"moves": moves.duplicate()})


func can_send_dialogue() -> bool:
	return (connected and not busy and pending.is_empty() and not yard.meditating
		and yard.duel.state != "active"
		and (role_nearby == "instructor" or (role_nearby == "visitor" and yard.scene == "tomb")))


func request_training_status() -> void:
	if yard.scene == "courtyard" and role_nearby == "instructor" and can_send_dialogue():
		input.release_focus()
		queue_chat("请查看我的修习。", "get_training_status")


func send_dialogue() -> void:
	var text := input.text.strip_edges()
	if not can_send_dialogue() or text.is_empty():
		return
	if text.to_utf8_buffer().size() > 512:
		announce("消息超过 512 字节，请缩短后发送。")
		return
	input.clear()
	input.release_focus()
	queue_chat(text)


func queue_chat(text: String, intent := "") -> void:
	var fields := {"npc": place, "message": text}
	if not intent.is_empty():
		fields["intent"] = intent
	append_dialogue(place, "你", text, true)
	begin_request("chat", fields)


func begin_request(op: String, fields: Dictionary) -> void:
	if busy or not pending.is_empty():
		return
	pending = {"op": op, "fields": fields, "id": connection.new_id()}
	retry_pending()


func retry_pending() -> void:
	if busy or pending.is_empty():
		return
	busy = true
	while heartbeating:
		await get_tree().process_frame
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
	if not connected:
		yard.meditating = false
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
			announce("全真剑法试练合格，外功现为 %d。" % growth.get("outer", 0))
		"meditate":
			if yard.meditating:
				announce("吐纳静坐，内力以三倍速度增长。")
			elif request["fields"]["enabled"]:
				announce("打坐随连接结束，可重新开始。")
			else:
				announce("已起身，恢复自然增长。")
		"elixir":
			announce("已服下一枚培元丹，内力增加至 %d。" % growth.get("inner", 0))
		"travel":
			announce("已抵达" + LOCATION_NAMES[yard.scene] + "。")
		"verify":
			announce("守门人已验过试帖。")
			append_dialogue("keeper", NPC_NAMES["keeper"], "试帖无误。石门今日闭着，可在此稍作歇息。", false)
		"chat":
			var npc: String = request["fields"]["npc"]
			var tool: Dictionary = answer.get("tool_result", {})
			var guidance: String = tool.get("guidance", "")
			var reply_text: String = answer.get("reply", "")
			if not guidance.is_empty() and not reply_text.contains(guidance):
				reply_text += "\n" + guidance
			append_dialogue(npc, NPC_NAMES[npc], reply_text, false, answer.get("degraded", false))
			if not guidance.is_empty():
				announce(guidance)
			elif not tool.is_empty() and not tool.get("ok", false):
				announce(error_text(tool))
			elif npc == "instructor" and answer.has("permit"):
				announce("已取得试帖，去右侧找陪练弟子。")
			else:
				announce("山门已连接")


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
	var status_button := find_child("TrainingStatusButton", true, false) as Button
	if status_button == null or not status_button.is_visible_in_tree() or status_button.disabled:
		fail_test("在教习旁可以查看修习")
		return
	status_button.pressed.emit()
	await wait_for_request()
	var instructor_history: Array = conversations.get("instructor", [])
	if stage != 1 or not feedback_text.text.contains("试练") or instructor_history.is_empty() \
			or not str(instructor_history.back()["text"]).contains(feedback_text.text):
		fail_test("查看修习同时更新手札与对话")
		return
	input.text = "请给我试帖。"
	input.text_submitted.emit(input.text)
	await wait_for_request()
	instructor_history = conversations.get("instructor", [])
	if stage != 1 or not permit.is_empty() or not feedback_text.text.contains("试练") \
			or instructor_history.is_empty() or not str(instructor_history.back()["text"]).contains(feedback_text.text):
		fail_test("未合格请帖的对话和手札使用同一拒绝理由")
		return
	input.text = "师父，这里是什么地方？"
	input.text_submitted.emit(input.text)
	await wait_for_request()
	instructor_history = conversations.get("instructor", [])
	if instructor_history.size() < 2 or instructor_history[-2]["text"] != "师父，这里是什么地方？" \
			or instructor_history.back()["player"] or str(instructor_history.back()["text"]).is_empty():
		fail_test("自由对话仍可发送")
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
	instructor_history = conversations.get("instructor", [])
	if instructor_history.is_empty() or not str(instructor_history.back()["text"]).contains("进度"):
		fail_test("NPC 对话和进度工具")
		return
	press_yard_key(KEY_E)
	await wait_for_request()
	if stage != 3 or permit.is_empty():
		fail_test("请帖")
		return
	instructor_history = conversations.get("instructor", [])
	if not feedback_text.text.contains("出山") or instructor_history.is_empty() \
			or not str(instructor_history.back()["text"]).contains(feedback_text.text):
		fail_test("请帖成功后显示出山指引")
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
	print("PASS: Godot 移动碰撞、受教试练、查看修习、请帖指引、自由对话、对练胜负和重连")
	get_tree().quit(0)


func press_yard_key(key_code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key_code
	event.pressed = true
	get_viewport().push_input(event, true)


func run_training_smoke() -> void:
	await sync_profile()
	if not connected or growth.get("outer") != 0:
		fail_test("初始化新养成档案")
		return
	await walk_to(Vector2(500, 538))
	press_yard_key(KEY_E)
	if yard.scene != "courtyard" or not feedback_text.text.contains("出山"):
		fail_test("未达条件拦截山门")
		return
	await walk_to(Vector2(350, 518))
	await walk_for("walk_up", 18)
	press_yard_key(KEY_E)
	await wait_for_request()
	select_sword_form()
	await wait_for_request()
	if stage != 2 or growth.get("outer") != 10:
		fail_test("师父教授全真剑法")
		return
	press_yard_key(KEY_E)
	await wait_for_request()
	await walk_for("walk_right", 40)
	await walk_for("walk_up", 10)
	if role_nearby != "senior":
		fail_test("走近清和师兄")
		return
	press_yard_key(KEY_E)
	select_sword_form()
	await wait_for_request()
	if stage != 3 or growth.get("outer") != 20:
		fail_test("师兄陪练及外功到账")
		return
	var previous_inner: int = int(growth["inner"])
	elixir_button.pressed.emit()
	await wait_for_request()
	if growth.get("elixirs") != 0 or growth.get("inner", 0) < previous_inner + 12:
		fail_test("服用培元丹")
		return
	sit_button.pressed.emit()
	await wait_for_request()
	if not yard.meditating:
		fail_test("进入打坐")
		return
	for i in 6:
		if growth.get("can_travel"):
			break
		await get_tree().create_timer(2.0).timeout
	if not growth.get("can_travel"):
		fail_test("在线打坐解锁出山")
		return
	await walk_for("walk_down", 37)
	await wait_for_request()
	if yard.meditating:
		fail_test("行走时起身")
		return
	await walk_to(Vector2(500, 538))
	press_yard_key(KEY_E)
	await wait_for_request()
	if yard.scene != "trail" or role_nearby in ["tomb_path", "market_path"]:
		fail_test("从内院山门步入驿道")
		return
	await walk_to(Vector2(490, 451))
	await walk_to(Vector2(183, 455))
	press_yard_key(KEY_E)
	await wait_for_request()
	if yard.scene != "tomb":
		fail_test("通过山径进入古墓")
		return
	var tomb_start: Vector2 = yard.player.position
	await walk_to(Vector2(544, 412))
	if yard.player.position.y >= tomb_start.y - 48 or role_nearby != "visitor":
		fail_test("在古墓行走及寻找守门人")
		return
	press_yard_key(KEY_E)
	await wait_for_request()
	if stage != 4:
		fail_test("古墓验帖")
		return
	await walk_to(Vector2(300, 520))
	press_yard_key(KEY_E)
	await wait_for_request()
	if yard.scene != "trail":
		fail_test("由古墓返回山门外驿道")
		return
	await walk_to(Vector2(500, 448))
	await walk_to(Vector2(837, 438))
	press_yard_key(KEY_E)
	await wait_for_request()
	if yard.scene != "market":
		fail_test("通过下山石阶进入集市")
		return
	await walk_to(Vector2(697, 446))
	press_yard_key(KEY_E)
	if not feedback_text.text.contains("热茶"):
		fail_test("市街茶铺交互")
		return
	connection.close()
	await sync_profile()
	if yard.scene != "market" or growth.get("outer") != 20 or growth.get("elixirs") != 0:
		fail_test("重连保留成长及位置")
		return
	await walk_to(Vector2(218, 514))
	press_yard_key(KEY_E)
	await wait_for_request()
	if yard.scene != "trail":
		fail_test("由市街返回山门外驿道")
		return
	await walk_to(Vector2(505, 440))
	await walk_to(Vector2(500, 221))
	press_yard_key(KEY_E)
	await wait_for_request()
	if yard.scene != "courtyard":
		fail_test("由山门外返回内院")
		return
	print("PASS: 真实输入覆盖练功、出山门、驿道分岔、古墓验帖、市街奉茶、原路返回和重连")
	get_tree().quit(0)


func select_sword_form() -> void:
	for index in [0, 1, 2]:
		practice_box.get_child(index).pressed.emit()
	submit_moves.pressed.emit()


func walk_for(binding: String, ticks: int) -> void:
	Input.action_press(binding)
	for i in ticks:
		await get_tree().physics_frame
	Input.action_release(binding)
	await get_tree().physics_frame


func walk_to(target: Vector2) -> void:
	var bindings := ["walk_left", "walk_right", "walk_up", "walk_down"]
	for frame in 230:
		var gap: Vector2 = target - yard.player.position
		if gap.length() < 10.0:
			break
		var desired := [gap.x < -5.0, gap.x > 5.0, gap.y < -5.0, gap.y > 5.0]
		for i in bindings.size():
			if desired[i]:
				Input.action_press(bindings[i])
			else:
				Input.action_release(bindings[i])
		await get_tree().physics_frame
	for binding in bindings:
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
	for destination in ["trail", "tomb", "market"]:
		if OS.get_cmdline_user_args().has("--" + destination + "-preview"):
			stage = 3
			update_snapshot({"growth": {"scene": destination, "inner": 32, "outer": 20,
				"power": 52, "elixirs": 0, "can_travel": true}})
	refresh()
	if not screenshot.is_empty():
		await get_tree().process_frame
		for i in 4:
			await RenderingServer.frame_post_draw
		var save_error := get_viewport().get_texture().get_image().save_png(screenshot)
		get_tree().quit(0 if save_error == OK else 1)
