extends Control

signal nearby_changed(role: String)
signal interacted(role: String)
signal match_changed

const Actor = preload("res://courtyard_actor.gd")
const Sparring = preload("res://sparring.gd")
const ART := "res://art/quanzhen-courtyard.png"
const WORLD_SIZE := Vector2i(1000, 667)
const ENTRY := Vector2(350, 518)
const TEACHER := Vector2(350, 383)
const STUDENT := Vector2(745, 368)
const DUEL_ENTRY := Vector2(641, 430)
const RADIUS := 92.0
const SPEED := 232.0

var duel := Sparring.new()
var player: CharacterBody2D
var instructor: CharacterBody2D
var disciple: CharacterBody2D
var nearby := ""
var action_pending := ""
var action_flash := 0.0
var input_blocked := false
var event_text := ""
var event_time := 0.0
const KEY_BINDINGS := {"walk_left": [KEY_A, KEY_LEFT], "walk_right": [KEY_D, KEY_RIGHT],
	"walk_up": [KEY_W, KEY_UP], "walk_down": [KEY_S, KEY_DOWN], "yard_interact": [KEY_E],
	"yard_strike": [KEY_J], "yard_guard": [KEY_K], "yard_dodge": [KEY_SPACE], "yard_leave": [KEY_ESCAPE]}

var canvas: TextureRect
var actors: Node2D
var floor_art: Sprite2D
var arena: Line2D
var cue: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var viewport := SubViewport.new()
	viewport.size = WORLD_SIZE
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.world_2d = World2D.new()
	add_child(viewport)
	canvas = TextureRect.new()
	canvas.texture = viewport.get_texture()
	canvas.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	var world := Node2D.new()
	viewport.add_child(world)
	floor_art = Sprite2D.new()
	floor_art.texture = load(ART)
	floor_art.centered = false
	floor_art.scale = Vector2(WORLD_SIZE) / floor_art.texture.get_size()
	world.add_child(floor_art)
	add_wall(world, Rect2(0, 0, 67, 667))
	add_wall(world, Rect2(932, 0, 68, 667))
	add_wall(world, Rect2(0, 0, 1000, 193))
	add_wall(world, Rect2(342, 192, 324, 47))
	add_wall(world, Rect2(0, 586, 1000, 81))
	arena = Line2D.new()
	arena.width = 3
	arena.default_color = Color("#f4d496a8")
	arena.closed = true
	for i in 64:
		var direction := Vector2.from_angle(float(i) * TAU / 64)
		arena.add_point(Vector2(708, 381) + direction * Vector2(147, 116))
	arena.hide()
	world.add_child(arena)
	actors = Node2D.new()
	actors.y_sort_enabled = true
	world.add_child(actors)
	player = add_actor("player", ENTRY, "你")
	instructor = add_actor("instructor", TEACHER, "全真教习")
	disciple = add_actor("disciple", STUDENT, "陪练弟子")
	cue = Label.new()
	cue.add_theme_font_size_override("font_size", 19)
	cue.add_theme_color_override("font_color", Color("#fff2c8"))
	cue.add_theme_color_override("font_shadow_color", Color("#321710"))
	cue.add_theme_constant_override("shadow_offset_x", 2)
	cue.add_theme_constant_override("shadow_offset_y", 2)
	cue.hide()
	world.add_child(cue)
	register_actions()
	resized.connect(fit_world)
	fit_world()
	update_nearby()


func fit_world() -> void:
	var ratio := minf(size.x / WORLD_SIZE.x, size.y / WORLD_SIZE.y)
	if ratio <= 0:
		return
	# Keep the view and physics in design pixels. The container scales together with them.
	canvas.size = Vector2(WORLD_SIZE)
	canvas.scale = Vector2.ONE * ratio
	canvas.position = (size - Vector2(WORLD_SIZE) * ratio) * 0.5


func register_actions() -> void:
	for action_name in KEY_BINDINGS:
		if InputMap.has_action(action_name):
			continue
		InputMap.add_action(action_name)
		for key_code in KEY_BINDINGS[action_name]:
			var binding := InputEventKey.new()
			binding.physical_keycode = key_code
			InputMap.action_add_event(action_name, binding)


func add_actor(role: String, at: Vector2, title: String) -> CharacterBody2D:
	var body := Actor.new()
	body.role = role
	body.position = at
	body.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	body.collision_layer = 2
	body.collision_mask = 3
	var hitbox := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 18
	hitbox.shape = shape
	body.add_child(hitbox)
	actors.add_child(body)
	var tag := Label.new()
	tag.text = title
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.position = Vector2(-65, 18)
	tag.size.x = 130
	tag.add_theme_font_override("font", get_theme_default_font())
	tag.add_theme_font_size_override("font_size", 18)
	tag.add_theme_color_override("font_color", Color("#fff3d8"))
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#26332ae8") if role != "player" else Color("#73362de8")
	background.content_margin_top = 2
	background.content_margin_bottom = 2
	tag.add_theme_stylebox_override("normal", background)
	body.add_child(tag)
	return body


func add_wall(parent: Node2D, rect: Rect2) -> void:
	var wall := StaticBody2D.new()
	wall.position = rect.get_center()
	var box := RectangleShape2D.new()
	box.size = rect.size
	var collider := CollisionShape2D.new()
	collider.shape = box
	wall.add_child(collider)
	parent.add_child(wall)


func _input(event: InputEvent) -> void:
	if input_blocked:
		return
	if event.is_action_pressed("yard_interact") and not event.is_echo():
		if duel.state != "active" and not nearby.is_empty():
			interacted.emit(nearby)
			get_viewport().set_input_as_handled()
	if duel.state != "active":
		return
	if event.is_action_pressed("yard_leave"):
		leave_duel()
		get_viewport().set_input_as_handled()
		return
	for button_name in ["strike", "guard", "dodge"]:
		if event.is_action_pressed("yard_" + button_name) and not event.is_echo():
			action_pending = button_name
			get_viewport().set_input_as_handled()
			return


func _physics_process(delta: float) -> void:
	if player == null:
		return
	var direction := Vector2.ZERO
	if not input_blocked:
		direction = Input.get_vector("walk_left", "walk_right", "walk_up", "walk_down")
	if duel.state == "active":
		step_duel(delta, direction)
	else:
		move_actor(player, direction * SPEED)
	update_nearby()


func move_actor(body: CharacterBody2D, speed: Vector2) -> void:
	body.velocity = speed
	body.move_and_slide()
	body.moving = body.get_real_velocity().length_squared() > 4.0
	if speed.length_squared() > 1.0:
		body.facing = speed.normalized()


func update_nearby() -> void:
	var role := ""
	if duel.state != "active":
		if player.position.distance_to(instructor.position) <= RADIUS:
			role = "instructor"
		elif player.position.distance_to(disciple.position) <= RADIUS:
			role = "disciple"
	instructor.highlighted = role == "instructor"
	disciple.highlighted = role == "disciple"
	if nearby != role:
		nearby = role
		nearby_changed.emit(role)


func start_duel() -> void:
	player.position = DUEL_ENTRY
	disciple.position = STUDENT
	duel.start()
	event_text = ""
	event_time = 0.0
	action_pending = ""
	arena.show()
	match_changed.emit()


func leave_duel() -> void:
	duel.leave()
	discard_duel_visuals()
	disciple.position = STUDENT
	update_nearby()
	match_changed.emit()


func discard_duel_visuals() -> void:
	player.action = "idle"
	disciple.action = "idle"
	disciple.moving = false
	cue.hide()
	arena.hide()
	action_pending = ""


func step_duel(delta: float, direction: Vector2) -> void:
	var action := action_pending
	action_pending = ""
	var update: Dictionary = duel.step(delta, player.position, disciple.position, action)
	var event: String = update.get("event", "")
	if event in ["hit", "miss", "guard", "dodge"] and duel.state == "active":
		action_flash = 0.17
		player.action = action
	action_flash = maxf(0.0, action_flash - delta)
	if action_flash == 0:
		player.action = "idle"
	var dash := direction if direction != Vector2.ZERO else Vector2(player.facing)
	if duel.dodge_time > 0:
		move_actor(player, dash * SPEED * 1.65)
	else:
		move_actor(player, direction * SPEED * (0.62 if duel.guard_time > 0 else 1.0))
	move_actor(disciple, update.get("opponent_velocity", Vector2.ZERO))
	disciple.facing = disciple.position.direction_to(player.position)
	disciple.action = "strike" if duel.opponent_phase == "windup" else "idle"
	cue.visible = duel.opponent_phase == "windup"
	cue.position = disciple.position + Vector2(-36, -91)
	cue.text = "对手蓄势"
	event_time = maxf(0.0, event_time - delta)
	if event_time <= 0:
		event_text = ""
	if not event.is_empty() and event != "windup":
		event_text = event
		event_time = 0.65
	if duel.state != "active":
		discard_duel_visuals()
		update_nearby()
	match_changed.emit()
