extends Node

const AudioManagerScript = preload("res://autoload/AudioManager.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")
const AUDIO_MANAGER_NODE_NAME: String = "AudioManager"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"

signal xp_changed(current_xp: int, xp_required: int, level: int)
signal level_up(new_level: int)
signal wave_changed(new_wave: int)
signal enemies_defeated_changed(total_defeated: int)
signal stats_updated()
signal run_reset()


class RunSummary extends RefCounted:
	var wave_reached: int = SaveSystem.DEFAULT_BEST_WAVE
	var level_reached: int = SaveSystem.DEFAULT_BEST_LEVEL
	var enemies_defeated: int = 0
	var best_wave: int = SaveSystem.DEFAULT_BEST_WAVE
	var best_level: int = SaveSystem.DEFAULT_BEST_LEVEL
	var best_enemies_defeated: int = SaveSystem.DEFAULT_BEST_ENEMIES_DEFEATED
	var new_best_wave: bool = false
	var new_best_level: bool = false
	var new_best_enemies_defeated: bool = false
	var is_new_record: bool = false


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
var enemies_defeated: int = 0

var damage_bonus: int = 0
var fire_rate_level: int = 0
var max_hp_bonus: int = 0

var best_wave: int = SaveSystem.DEFAULT_BEST_WAVE
var best_level: int = SaveSystem.DEFAULT_BEST_LEVEL
var best_enemies_defeated: int = SaveSystem.DEFAULT_BEST_ENEMIES_DEFEATED

var _run_start_best_wave: int = SaveSystem.DEFAULT_BEST_WAVE
var _run_start_best_level: int = SaveSystem.DEFAULT_BEST_LEVEL
var _run_start_best_enemies_defeated: int = SaveSystem.DEFAULT_BEST_ENEMIES_DEFEATED
var _last_run_summary: RunSummary = null


func _ready() -> void:
	_configure_android_back_handling()
	_load_best_records()
	_snapshot_run_baselines()
	call_deferred("_apply_saved_settings")


func reset_run() -> void:
	xp = 0
	level = 1
	xp_to_next_level = _calculate_xp_to_next_level(level)
	wave = 1
	enemies_defeated = 0

	damage_bonus = 0
	fire_rate_level = 0
	max_hp_bonus = 0

	_last_run_summary = null
	_snapshot_run_baselines()

	xp_changed.emit(xp, xp_to_next_level, level)
	wave_changed.emit(wave)
	enemies_defeated_changed.emit(enemies_defeated)
	stats_updated.emit()
	run_reset.emit()


func record_enemy_defeated(count: int = 1) -> void:
	if count <= 0:
		return

	enemies_defeated += count
	if enemies_defeated > best_enemies_defeated:
		best_enemies_defeated = enemies_defeated
	enemies_defeated_changed.emit(enemies_defeated)


func finalize_run() -> RunSummary:
	_update_best_records(true)

	var summary: RunSummary = RunSummary.new()
	summary.wave_reached = maxi(wave, SaveSystem.MIN_BEST_WAVE)
	summary.level_reached = maxi(level, SaveSystem.MIN_BEST_LEVEL)
	summary.enemies_defeated = maxi(enemies_defeated, SaveSystem.MIN_BEST_ENEMIES_DEFEATED)
	summary.best_wave = maxi(best_wave, summary.wave_reached)
	summary.best_level = maxi(best_level, summary.level_reached)
	summary.best_enemies_defeated = maxi(best_enemies_defeated, summary.enemies_defeated)
	summary.new_best_wave = summary.wave_reached > _run_start_best_wave
	summary.new_best_level = summary.level_reached > _run_start_best_level
	summary.new_best_enemies_defeated = summary.enemies_defeated > _run_start_best_enemies_defeated
	summary.is_new_record = (
		summary.new_best_wave
		or summary.new_best_level
		or summary.new_best_enemies_defeated
	)

	_last_run_summary = summary
	return summary


func get_last_run_summary() -> RunSummary:
	if _last_run_summary != null:
		return _last_run_summary

	var fallback: RunSummary = RunSummary.new()
	fallback.wave_reached = maxi(wave, SaveSystem.MIN_BEST_WAVE)
	fallback.level_reached = maxi(level, SaveSystem.MIN_BEST_LEVEL)
	fallback.enemies_defeated = maxi(enemies_defeated, SaveSystem.MIN_BEST_ENEMIES_DEFEATED)
	fallback.best_wave = maxi(best_wave, fallback.wave_reached)
	fallback.best_level = maxi(best_level, fallback.level_reached)
	fallback.best_enemies_defeated = maxi(best_enemies_defeated, fallback.enemies_defeated)
	fallback.is_new_record = false
	return fallback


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


func _configure_android_back_handling() -> void:
	var tree: SceneTree = get_tree()
	if tree != null:
		# Handle NOTIFICATION_WM_GO_BACK_REQUEST per scene instead of auto-quitting on Android.
		tree.quit_on_go_back = false


func _apply_saved_settings() -> void:
	if not is_inside_tree():
		return
	var settings: Dictionary[String, bool] = SaveSystem.load_settings()
	var audio_muted: bool = (
		settings[SaveSystem.KEY_AUDIO_MUTED]
		if settings.has(SaveSystem.KEY_AUDIO_MUTED)
		else SaveSystem.DEFAULT_AUDIO_MUTED
	)
	var haptics_enabled: bool = (
		settings[SaveSystem.KEY_HAPTICS_ENABLED]
		if settings.has(SaveSystem.KEY_HAPTICS_ENABLED)
		else SaveSystem.DEFAULT_HAPTICS_ENABLED
	)

	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return

	var audio_node: Node = tree.root.get_node_or_null(AUDIO_MANAGER_NODE_NAME)
	if is_instance_valid(audio_node) and audio_node is AudioManagerScript:
		(audio_node as AudioManagerScript).set_muted(AudioManagerScript.BUS_MASTER, audio_muted)

	var feedback_node: Node = tree.root.get_node_or_null(COMBAT_FEEDBACK_NODE_NAME)
	if is_instance_valid(feedback_node) and feedback_node is CombatFeedbackScript:
		(feedback_node as CombatFeedbackScript).set_haptics_enabled(haptics_enabled)


func _load_best_records() -> void:
	var saved_data: Dictionary[String, int] = SaveSystem.load_data()
	if saved_data.has(SaveSystem.KEY_BEST_WAVE):
		best_wave = saved_data[SaveSystem.KEY_BEST_WAVE]
	if saved_data.has(SaveSystem.KEY_BEST_LEVEL):
		best_level = saved_data[SaveSystem.KEY_BEST_LEVEL]
	if saved_data.has(SaveSystem.KEY_BEST_ENEMIES_DEFEATED):
		best_enemies_defeated = saved_data[SaveSystem.KEY_BEST_ENEMIES_DEFEATED]


func _snapshot_run_baselines() -> void:
	_run_start_best_wave = maxi(best_wave, SaveSystem.MIN_BEST_WAVE)
	_run_start_best_level = maxi(best_level, SaveSystem.MIN_BEST_LEVEL)
	_run_start_best_enemies_defeated = maxi(best_enemies_defeated, SaveSystem.MIN_BEST_ENEMIES_DEFEATED)


func _update_best_records(force_persist: bool = false) -> void:
	var has_new_record: bool = (
		wave > best_wave
		or level > best_level
		or enemies_defeated > best_enemies_defeated
	)
	if not has_new_record and not force_persist:
		return

	var updated: Dictionary[String, int] = SaveSystem.update_all_best_records(
		maxi(wave, best_wave),
		maxi(level, best_level),
		maxi(enemies_defeated, best_enemies_defeated)
	)
	if updated.has(SaveSystem.KEY_BEST_WAVE):
		best_wave = updated[SaveSystem.KEY_BEST_WAVE]
	if updated.has(SaveSystem.KEY_BEST_LEVEL):
		best_level = updated[SaveSystem.KEY_BEST_LEVEL]
	if updated.has(SaveSystem.KEY_BEST_ENEMIES_DEFEATED):
		best_enemies_defeated = updated[SaveSystem.KEY_BEST_ENEMIES_DEFEATED]
