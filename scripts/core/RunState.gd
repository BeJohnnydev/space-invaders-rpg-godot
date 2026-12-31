extends Node

signal xp_changed(current_xp: int, xp_required: int, level: int)
signal level_up(new_level: int)
signal wave_changed(new_wave: int)
signal stats_updated()
signal run_reset()

const INITIAL_XP_TO_NEXT_LEVEL: int = 100
const XP_INCREMENT_PER_LEVEL: int = 50

const UPGRADE_DAMAGE: String = "damage"
const UPGRADE_FIRE_RATE: String = "fire_rate"
const UPGRADE_MAX_HP: String = "max_hp"

const DAMAGE_UPGRADE_STEP: int = 5
const FIRE_RATE_UPGRADE_STEP: int = 1
const MAX_HP_UPGRADE_STEP: int = 20

var xp: int = 0
var xp_to_next_level: int = INITIAL_XP_TO_NEXT_LEVEL
var level: int = 1
var wave: int = 1

var damage_bonus: int = 0
var fire_rate_level: int = 0
var max_hp_bonus: int = 0

var best_wave: int = SaveSystem.DEFAULT_BEST_WAVE
var best_level: int = SaveSystem.DEFAULT_BEST_LEVEL


func _ready() -> void:
	_load_best_records()


func reset_run() -> void:
	xp = 0
	level = 1
	xp_to_next_level = _calculate_xp_to_next_level(level)
	wave = 1

	damage_bonus = 0
	fire_rate_level = 0
	max_hp_bonus = 0

	xp_changed.emit(xp, xp_to_next_level, level)
	wave_changed.emit(wave)
	stats_updated.emit()
	run_reset.emit()


func add_xp(amount: int) -> void:
	if amount < 0:
		push_warning("RunState: Ignoring negative XP amount (%d)." % amount)
		return
	if amount == 0:
		return

	xp += amount

	var gained_levels: Array[int] = []
	while xp >= xp_to_next_level:
		xp -= xp_to_next_level
		level += 1
		xp_to_next_level = _calculate_xp_to_next_level(level)
		gained_levels.append(level)

	if not gained_levels.is_empty():
		_update_best_records()

	xp_changed.emit(xp, xp_to_next_level, level)

	for new_level: int in gained_levels:
		level_up.emit(new_level)


func advance_wave() -> void:
	wave += 1
	_update_best_records()
	wave_changed.emit(wave)


func apply_upgrade(upgrade_id: String) -> void:
	match upgrade_id:
		UPGRADE_DAMAGE:
			damage_bonus += DAMAGE_UPGRADE_STEP
		UPGRADE_FIRE_RATE:
			fire_rate_level += FIRE_RATE_UPGRADE_STEP
		UPGRADE_MAX_HP:
			max_hp_bonus += MAX_HP_UPGRADE_STEP
		_:
			push_warning("RunState: Unknown upgrade_id '%s'." % upgrade_id)
			return

	stats_updated.emit()


func _calculate_xp_to_next_level(target_level: int) -> int:
	var clamped_level: int = maxi(target_level, 1)
	return INITIAL_XP_TO_NEXT_LEVEL + (clamped_level - 1) * XP_INCREMENT_PER_LEVEL


func _load_best_records() -> void:
	var saved_data: Dictionary[String, int] = SaveSystem.load_data()
	if saved_data.has(SaveSystem.KEY_BEST_WAVE):
		best_wave = saved_data[SaveSystem.KEY_BEST_WAVE]
	if saved_data.has(SaveSystem.KEY_BEST_LEVEL):
		best_level = saved_data[SaveSystem.KEY_BEST_LEVEL]


func _update_best_records() -> void:
	if wave <= best_wave and level <= best_level:
		return

	var updated: Dictionary[String, int] = SaveSystem.update_best_records(
		maxi(wave, best_wave),
		maxi(level, best_level)
	)
	if updated.has(SaveSystem.KEY_BEST_WAVE):
		best_wave = updated[SaveSystem.KEY_BEST_WAVE]
	if updated.has(SaveSystem.KEY_BEST_LEVEL):
		best_level = updated[SaveSystem.KEY_BEST_LEVEL]
