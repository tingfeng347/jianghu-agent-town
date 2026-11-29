extends SceneTree

const Sparring = preload("res://sparring.gd")
const NEAR := Vector2(55, 0)
const FAR := Vector2(200, 0)
const TICK := 1.0 / 60.0

var failures: Array[String] = []


func _initialize() -> void:
	var duel := Sparring.new()
	expect(duel.state == "idle", "starts idle")
	duel.start()
	expect(duel.state == "active", "starts active")
	expect(duel.step(TICK, Vector2.ZERO, FAR)["opponent_velocity"].x < 0, "opponent approaches player")
	expect(duel.step(TICK, Vector2.ZERO, FAR, "strike")["event"] == "miss", "out of range strike misses")
	expect(duel.opponent_hp == 100, "miss deals no damage")
	expect(duel.step(TICK, Vector2.ZERO, NEAR, "strike")["event"] != "hit", "cannot strike within cooldown")

	duel.start()
	duel.jade_form = true
	expect(duel.issue_action("strike", 0) == "jade_hit" and duel.opponent_hp == 70, "equipped jade form adds eight damage")
	duel.jade_form = false
	duel.huashan_form = true
	duel.start()
	expect(duel.issue_action("strike", 0) == "huashan_hit" and duel.opponent_hp == 72,
		"unarmed Huashan form adds six damage")
	duel.huashan_form = false
	duel.start()
	var player_hp := take_turn(duel, "")
	expect(player_hp < 100, "unguarded opponent strike lands")
	duel.start()
	expect(take_turn(duel, "guard") > player_hp, "guard reduces damage")
	expect(duel.stamina < 100, "guard costs stamina")
	duel.start()
	expect(is_equal_approx(take_turn(duel, "dodge"), 100), "dodge prevents damage")
	expect(duel.stamina < 100, "dodge costs stamina")

	duel.start()
	for _frame in range(360):
		if duel.state != "active":
			break
		duel.step(TICK, Vector2.ZERO, NEAR, "strike")
	expect(duel.state == "won" and duel.opponent_hp == 0, "duel can end in victory")

	duel.start()
	expect(duel.state == "active" and duel.opponent_hp == 100 and duel.player_hp == 100,
		"retry restores both combatants")
	for _frame in range(720):
		if duel.state != "active":
			break
		duel.step(TICK, Vector2.ZERO, NEAR)
	expect(duel.state == "lost" and duel.player_hp == 0, "duel can end in defeat")
	duel.leave()
	expect(duel.state == "idle" and duel.stamina == 100, "leaving resets the duel")
	if failures.is_empty():
		print("PASS: sparring approach, reach, cooldown, guard, dodge, wins, losses, retry, exit")
	else:
		for failure in failures:
			push_error(failure)
	quit(0 if failures.is_empty() else 1)


func take_turn(duel: RefCounted, action: String) -> float:
	var acted := false
	for _frame in range(180):
		var command := ""
		if not acted and duel.opponent_phase == "windup" and duel.phase_time <= TICK * 5:
			acted = true
			command = action
		duel.step(TICK, Vector2.ZERO, NEAR, command)
		if duel.opponent_phase == "recover":
			return duel.player_hp
	expect(false, "opponent did not finish its first turn")
	return duel.player_hp


func expect(condition: bool, detail: String) -> void:
	if not condition:
		failures.append(detail)
