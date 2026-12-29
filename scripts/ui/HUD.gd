extends CanvasLayer

const RunStateScript = preload("res://scripts/core/RunState.gd")
const PlayerScript = preload("res://scenes/gameplay/Player.gd")
const RUN_STATE_NODE_NAME: String = "RunState"

@export var wave_label: Label = null
@export var level_label: Label = null
@export var xp_bar: Range = null # Accepts ProgressBar or TextureProgressBar
@export var xp_label: Label = null
@export var best_record_label: Label = null
@export var hp_bar: Range = null # Accepts ProgressBar or TextureProgressBar
@export var hp_label: Label = null
@export var player: Area2D = null

var _run_state: RunStateScript = null
var _player: PlayerScript = null


func _ready() -> void:
	_resolve_node_references()
	_connect_run_state()
	_connect_player()
	refresh_display()


func _exit_tree() -> void:
	_disconnect_run_state()
	_disconnect_player()


func refresh_display() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_update_wave_display(run_state.wave)
		_update_level_display(run_state.level)
		_update_xp_display(run_state.xp, run_state.xp_to_next_level)
		_update_best_record_display(run_state.best_wave, run_state.best_level)

	if is_instance_valid(_player):
		_update_hp_display(_player.current_hp, _player.max_hp)


func _resolve_node_references() -> void:
	if wave_label == null:
		wave_label = _find_optional_label("WaveLabel")
	if level_label == null:
		level_label = _find_optional_label("LevelLabel")
	if xp_bar == null:
		xp_bar = _find_optional_range("XpBar")
	if xp_label == null:
		xp_label = _find_optional_label("XpLabel")
	if best_record_label == null:
		best_record_label = _find_optional_label("BestRecordLabel")
	if hp_bar == null:
		hp_bar = _find_optional_range("HpBar")
	if hp_label == null:
		hp_label = _find_optional_label("HpLabel")
	if player == null:
		var parent_node: Node = get_parent()
		if is_instance_valid(parent_node):
			var candidate: Node = parent_node.get_node_or_null("Player")
			if is_instance_valid(candidate) and candidate is Area2D:
				player = candidate as Area2D


func _find_optional_label(node_name: String) -> Label:
	var found: Node = find_child(node_name, true, false)
	if is_instance_valid(found) and found is Label:
		return found as Label
	return null


func _find_optional_range(node_name: String) -> Range:
	var found: Node = find_child(node_name, true, false)
	if is_instance_valid(found) and found is Range:
		return found as Range
	return null


func _get_run_state() -> RunStateScript:
	if is_instance_valid(_run_state):
		return _run_state
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var run_state_node: Node = tree.root.get_node_or_null(RUN_STATE_NODE_NAME)
	if is_instance_valid(run_state_node) and run_state_node is RunStateScript:
		_run_state = run_state_node as RunStateScript
		return _run_state
	return null


func _connect_run_state() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state == null:
		push_warning("HUD: RunState autoload is unavailable; HUD will not receive progression updates.")
		return

	if not run_state.xp_changed.is_connected(_on_xp_changed):
		run_state.xp_changed.connect(_on_xp_changed)
	if not run_state.level_up.is_connected(_on_level_up):
		run_state.level_up.connect(_on_level_up)
	if not run_state.wave_changed.is_connected(_on_wave_changed):
		run_state.wave_changed.connect(_on_wave_changed)
	if not run_state.stats_updated.is_connected(_on_stats_updated):
		run_state.stats_updated.connect(_on_stats_updated)


func _disconnect_run_state() -> void:
	if is_instance_valid(_run_state):
		if _run_state.xp_changed.is_connected(_on_xp_changed):
			_run_state.xp_changed.disconnect(_on_xp_changed)
		if _run_state.level_up.is_connected(_on_level_up):
			_run_state.level_up.disconnect(_on_level_up)
		if _run_state.wave_changed.is_connected(_on_wave_changed):
			_run_state.wave_changed.disconnect(_on_wave_changed)
		if _run_state.stats_updated.is_connected(_on_stats_updated):
			_run_state.stats_updated.disconnect(_on_stats_updated)
	_run_state = null


func _connect_player() -> void:
	if not is_instance_valid(player):
		return
	if not (player is PlayerScript):
		push_warning("HUD: Assigned player node does not use Player.gd; skipping health binding.")
		return

	_player = player as PlayerScript
	if not _player.health_changed.is_connected(_on_player_health_changed):
		_player.health_changed.connect(_on_player_health_changed)


func _disconnect_player() -> void:
	if is_instance_valid(_player) and _player.health_changed.is_connected(_on_player_health_changed):
		_player.health_changed.disconnect(_on_player_health_changed)
	_player = null


func _on_xp_changed(current_xp: int, xp_required: int, current_level: int) -> void:
	_update_xp_display(current_xp, xp_required)
	_update_level_display(current_level)
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_update_best_record_display(run_state.best_wave, run_state.best_level)


func _on_level_up(new_level: int) -> void:
	_update_level_display(new_level)
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_update_best_record_display(run_state.best_wave, run_state.best_level)


func _on_wave_changed(new_wave: int) -> void:
	_update_wave_display(new_wave)
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_update_best_record_display(run_state.best_wave, run_state.best_level)


func _on_stats_updated() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_update_best_record_display(run_state.best_wave, run_state.best_level)
	if is_instance_valid(_player):
		_update_hp_display(_player.current_hp, _player.max_hp)


func _on_player_health_changed(current_hp: int, max_hp: int) -> void:
	_update_hp_display(current_hp, max_hp)


func _update_wave_display(current_wave: int) -> void:
	if is_instance_valid(wave_label):
		wave_label.text = "Wave %d" % maxi(current_wave, 1)


func _update_level_display(current_level: int) -> void:
	if is_instance_valid(level_label):
		level_label.text = "Lv. %d" % maxi(current_level, 1)


func _update_xp_display(current_xp: int, xp_required: int) -> void:
	var safe_required: int = maxi(xp_required, 1)
	var safe_xp: int = clampi(current_xp, 0, safe_required)
	if is_instance_valid(xp_bar):
		xp_bar.min_value = 0.0
		xp_bar.max_value = float(safe_required)
		xp_bar.value = float(safe_xp)
	if is_instance_valid(xp_label):
		xp_label.text = "XP %d / %d" % [maxi(current_xp, 0), safe_required]


func _update_best_record_display(best_wave: int, best_level: int) -> void:
	if is_instance_valid(best_record_label):
		best_record_label.text = "Best W%d / Lv.%d" % [maxi(best_wave, 1), maxi(best_level, 1)]


func _update_hp_display(current_hp: int, max_hp: int) -> void:
	var safe_max: int = maxi(max_hp, 1)
	var safe_hp: int = clampi(current_hp, 0, safe_max)
	if is_instance_valid(hp_bar):
		hp_bar.min_value = 0.0
		hp_bar.max_value = float(safe_max)
		hp_bar.value = float(safe_hp)
	if is_instance_valid(hp_label):
		hp_label.text = "HP %d / %d" % [safe_hp, safe_max]
