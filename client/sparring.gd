extends RefCounted

const MAX_HP := 100.0
const MAX_STAMINA := 100.0
const OPPONENT_SPEED := 108.0
const OPPONENT_REACH := 70.0
const APPROACH_DISTANCE := 55.0
const PLAYER_REACH := 78.0
const WINDUP_SECONDS := 0.64
const RECOVERY_SECONDS := 0.67

var state := "idle"
var player_hp := MAX_HP
var opponent_hp := MAX_HP
var opponent_max_hp := MAX_HP
var opponent_damage := 18.0
var stamina := MAX_STAMINA
var opponent_phase := "approach"
var phase_time := 0.0
var player_cooldown := 0.0
var guard_time := 0.0
var dodge_time := 0.0
var jade_form := false
var huashan_form := false
var strike_bonus := 0
var breath_bonus := 0.0


func start(health := MAX_HP, damage := 18.0) -> void:
	opponent_max_hp = health
	opponent_damage = damage
	reset("active")


func leave() -> void:
	reset("idle")


func reset(next_state: String) -> void:
	state = next_state
	player_hp = MAX_HP
	opponent_hp = opponent_max_hp
	stamina = MAX_STAMINA
	opponent_phase = "approach"
	phase_time = 0.0
	player_cooldown = 0.0
	guard_time = 0.0
	dodge_time = 0.0


func step(delta: float, player_pos: Vector2, opponent_pos: Vector2, action: String = "") -> Dictionary:
	if state != "active":
		return outcome(Vector2.ZERO, false, "")

	tick_player(delta)
	var gap := player_pos - opponent_pos
	var distance := gap.length()
	var event := issue_action(action, distance)
	var dodge_started := event == "dodge"
	if opponent_hp <= 0:
		state = "won"
		return outcome(Vector2.ZERO, false, "won")

	phase_time = maxf(0.0, phase_time - delta)
	var opponent_velocity := Vector2.ZERO
	match opponent_phase:
		"approach":
			if distance <= APPROACH_DISTANCE:
				opponent_phase = "windup"
				phase_time = WINDUP_SECONDS
				if event.is_empty():
					event = "windup"
			else:
				opponent_velocity = gap.normalized() * OPPONENT_SPEED
		"windup":
			if phase_time <= 0:
				opponent_phase = "recover"
				phase_time = RECOVERY_SECONDS
				event = take_opponent_hit(distance)
		"recover":
			if phase_time <= 0:
				opponent_phase = "approach"
	return outcome(opponent_velocity, dodge_started, event)


func tick_player(delta: float) -> void:
	player_cooldown = maxf(0.0, player_cooldown - delta)
	guard_time = maxf(0.0, guard_time - delta)
	dodge_time = maxf(0.0, dodge_time - delta)
	if guard_time <= 0 and dodge_time <= 0:
		stamina = minf(MAX_STAMINA, stamina + delta * (23.0 + breath_bonus))


func issue_action(action: String, distance: float) -> String:
	if action.is_empty() or player_cooldown > 0:
		return ""
	match action:
		"strike":
			if not spend(16.0, 0.48):
				return "tired"
			if distance > PLAYER_REACH:
				return "miss"
			var damage := 30.0 if opponent_phase == "recover" else 22.0
			var hit := "hit"
			if jade_form and stamina >= 4.0:
				stamina -= 4.0
				damage += 8.0
				hit = "jade_hit"
			elif huashan_form and stamina >= 4.0:
				stamina -= 4.0
				damage += 6.0
				hit = "huashan_hit"
			opponent_hp = maxf(0.0, opponent_hp - damage - strike_bonus)
			return hit
		"guard":
			if not spend(12.0, 0.40):
				return "tired"
			guard_time = 0.34
			return "guard"
		"dodge":
			if not spend(24.0, 0.55):
				return "tired"
			dodge_time = 0.22
			return "dodge"
	return ""


func spend(cost: float, cooldown: float) -> bool:
	if stamina < cost:
		return false
	stamina -= cost
	player_cooldown = cooldown
	return true


func take_opponent_hit(distance: float) -> String:
	if distance > OPPONENT_REACH:
		return "opponent_miss"
	if dodge_time > 0:
		return "evaded"
	var defended := guard_time > 0
	player_hp = maxf(0.0, player_hp - (4.0 if defended else opponent_damage))
	if player_hp <= 0:
		state = "lost"
		return "lost"
	return "blocked" if defended else "hurt"


func outcome(opponent_velocity: Vector2, dodge_started: bool, event: String) -> Dictionary:
	return {"opponent_velocity": opponent_velocity, "dodge": dodge_started, "event": event}
