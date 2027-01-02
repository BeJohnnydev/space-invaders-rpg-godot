extends CanvasLayer

const RunStateScript = preload("res://scripts/core/RunState.gd")
const PlayerScript = preload("res://scenes/gameplay/Player.gd")
const RUN_STATE_NODE_NAME: String = "RunState"

const PAUSE_ICON_TEXT: String = "||"
const RESUME_ICON_TEXT: String = ">"

signal pause_requested()
signal resume_requested()
signal restart_requested()
signal main_menu_requested()
signal back_requested()

@export var wave_label: Label = null
@export var level_label: Label = null
@export var xp_bar: Range = null # Accepts ProgressBar or TextureProgressBar
@export var xp_label: Label = null
@export var best_record_label: Label = null
@export var hp_bar: Range = null # Accepts ProgressBar or TextureProgressBar
@export var hp_label: Label = null
@export var player: Area2D = null
@export var pause_button: Button = null
@export var pause_overlay: Control = null
@export var resume_button: Button = null
@export var restart_button: Button = null
@export var main_menu_button: Button = null

var _run_state: RunStateScript = null
var _player: PlayerScript = null
var _is_paused: bool = false
var _paused_locally: bool = false


func _ready() -> void:
	# Keep pause toggle and pause overlay buttons interactive while SceneTree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_resolve_node_references()
	_connect_run_state()
	_connect_player()
	_connect_pause_controls()
	set_pause_state(false)
	refresh_display()


func _exit_tree() -> void:
	_disconnect_run_state()
	_disconnect_player()
	_disconnect_pause_controls()
	if _paused_locally:
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false
		_paused_locally = false


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch_event: InputEventScreenTouch = event as InputEventScreenTouch
		if touch_event.pressed and _is_point_over_pause_button(touch_event.position):
			var viewport: Viewport = get_viewport()
			if viewport != null:
				viewport.set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not event.is_echo():
		var viewport: Viewport = get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()
		if back_requested.get_connections().size() > 0:
			back_requested.emit()
		else:
			_toggle_pause_action()


func refresh_display() -> void:
	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		_update_wave_display(run_state.wave)
		_update_level_display(run_state.level)
		_update_xp_display(run_state.xp, run_state.xp_to_next_level)
		_update_best_record_display(run_state.best_wave, run_state.best_level)

	if is_instance_valid(_player):
		_update_hp_display(_player.current_hp, _player.max_hp)


func set_pause_state(is_paused: bool) -> void:
	_is_paused = is_paused
	if is_instance_valid(pause_overlay):
		pause_overlay.visible = _is_paused
	if is_instance_valid(pause_button):
		pause_button.text = RESUME_ICON_TEXT if _is_paused else PAUSE_ICON_TEXT


func is_pause_overlay_visible() -> bool:
	return _is_paused


func set_pause_button_enabled(enabled: bool) -> void:
	if is_instance_valid(pause_button):
		pause_button.disabled = not enabled


func _is_point_over_pause_button(screen_position: Vector2) -> bool:
	if not visible or not is_instance_valid(pause_button) or not pause_button.is_visible_in_tree():
		return false
	var local_position: Vector2 = pause_button.get_global_transform_with_canvas().affine_inverse() * screen_position
	return Rect2(Vector2.ZERO, pause_button.size).has_point(local_position)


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
	if pause_button == null:
		pause_button = _find_optional_button("PauseButton")
	if pause_overlay == null:
		pause_overlay = _find_optional_control("PauseOverlay")
	if resume_button == null:
		resume_button = _find_optional_button("ResumeButton")
	if restart_button == null:
		restart_button = _find_optional_button("RestartButton")
	if main_menu_button == null:
		main_menu_button = _find_optional_button("MainMenuButton")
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


func _find_optional_button(node_name: String) -> Button:
	var found: Node = find_child(node_name, true, false)
	if is_instance_valid(found) and found is Button:
		return found as Button
	return null


func _find_optional_control(node_name: String) -> Control:
	var found: Node = find_child(node_name, true, false)
	if is_instance_valid(found) and found is Control:
		return found as Control
	return null


func _connect_pause_controls() -> void:
	if is_instance_valid(pause_button) and not pause_button.pressed.is_connected(_on_pause_button_pressed):
		pause_button.pressed.connect(_on_pause_button_pressed)
	if is_instance_valid(resume_button) and not resume_button.pressed.is_connected(_on_resume_button_pressed):
		resume_button.pressed.connect(_on_resume_button_pressed)
	if is_instance_valid(restart_button) and not restart_button.pressed.is_connected(_on_restart_button_pressed):
		restart_button.pressed.connect(_on_restart_button_pressed)
	if is_instance_valid(main_menu_button) and not main_menu_button.pressed.is_connected(_on_main_menu_button_pressed):
		main_menu_button.pressed.connect(_on_main_menu_button_pressed)


func _disconnect_pause_controls() -> void:
	if is_instance_valid(pause_button) and pause_button.pressed.is_connected(_on_pause_button_pressed):
		pause_button.pressed.disconnect(_on_pause_button_pressed)
	if is_instance_valid(resume_button) and resume_button.pressed.is_connected(_on_resume_button_pressed):
		resume_button.pressed.disconnect(_on_resume_button_pressed)
	if is_instance_valid(restart_button) and restart_button.pressed.is_connected(_on_restart_button_pressed):
		restart_button.pressed.disconnect(_on_restart_button_pressed)
	if is_instance_valid(main_menu_button) and main_menu_button.pressed.is_connected(_on_main_menu_button_pressed):
		main_menu_button.pressed.disconnect(_on_main_menu_button_pressed)


func _on_pause_button_pressed() -> void:
	_toggle_pause_action()


func _toggle_pause_action() -> void:
	if _is_paused:
		_on_resume_button_pressed()
		return

	if pause_requested.get_connections().size() > 0:
		pause_requested.emit()
	else:
		# Standalone fallback when HUD is run without Main.gd coordinator.
		var tree: SceneTree = get_tree()
		if tree != null and not tree.paused:
			tree.paused = true
			_paused_locally = true
			set_pause_state(true)


func _on_resume_button_pressed() -> void:
	if resume_requested.get_connections().size() > 0:
		resume_requested.emit()
	elif _paused_locally:
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false
		_paused_locally = false
		set_pause_state(false)


func _on_restart_button_pressed() -> void:
	restart_requested.emit()


func _on_main_menu_button_pressed() -> void:
	main_menu_requested.emit()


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
