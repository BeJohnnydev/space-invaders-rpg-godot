extends Control

const RunStateScript = preload("res://scripts/core/RunState.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")

const RUN_STATE_NODE_NAME: String = "RunState"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"
const DEFAULT_GAMEPLAY_SCENE_PATH: String = "res://scenes/main/Main.tscn"
const DEFAULT_MAIN_MENU_SCENE_PATH: String = "res://scenes/ui/MainMenu.tscn"

@export_file("*.tscn") var gameplay_scene_path: String = DEFAULT_GAMEPLAY_SCENE_PATH
@export_file("*.tscn") var main_menu_scene_path: String = DEFAULT_MAIN_MENU_SCENE_PATH

@export var new_record_badge: Control = null
@export var new_record_label: Label = null
@export var wave_value_label: Label = null
@export var level_value_label: Label = null
@export var enemies_value_label: Label = null
@export var best_summary_label: Label = null
@export var retry_button: Button = null
@export var main_menu_button: Button = null

var _run_state: RunStateScript = null
var _combat_feedback: CombatFeedbackScript = null
var _is_transitioning: bool = false
var _last_back_request_frame: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.quit_on_go_back = false
		tree.paused = false

	_resolve_node_references()
	_connect_ui_signals()
	refresh_summary()


func _exit_tree() -> void:
	_disconnect_ui_signals()
	_run_state = null
	_combat_feedback = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back_request()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not event.is_echo():
		var viewport: Viewport = get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()
		_handle_back_request()


func refresh_summary() -> void:
	var wave_reached: int = SaveSystem.DEFAULT_BEST_WAVE
	var level_reached: int = SaveSystem.DEFAULT_BEST_LEVEL
	var enemies_defeated: int = 0
	var best_wave: int = SaveSystem.DEFAULT_BEST_WAVE
	var best_level: int = SaveSystem.DEFAULT_BEST_LEVEL
	var best_enemies: int = SaveSystem.DEFAULT_BEST_ENEMIES_DEFEATED
	var is_new_record: bool = false
	var new_record_text: String = "NEW RECORD!"

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		var summary: RunStateScript.RunSummary = run_state.get_last_run_summary()
		wave_reached = summary.wave_reached
		level_reached = summary.level_reached
		enemies_defeated = summary.enemies_defeated
		best_wave = summary.best_wave
		best_level = summary.best_level
		best_enemies = summary.best_enemies_defeated
		is_new_record = summary.is_new_record
		new_record_text = _format_new_record_text(summary)
	else:
		var saved: Dictionary[String, int] = SaveSystem.load_data()
		if saved.has(SaveSystem.KEY_BEST_WAVE):
			best_wave = saved[SaveSystem.KEY_BEST_WAVE]
		if saved.has(SaveSystem.KEY_BEST_LEVEL):
			best_level = saved[SaveSystem.KEY_BEST_LEVEL]
		if saved.has(SaveSystem.KEY_BEST_ENEMIES_DEFEATED):
			best_enemies = saved[SaveSystem.KEY_BEST_ENEMIES_DEFEATED]

	if is_instance_valid(wave_value_label):
		wave_value_label.text = "Wave %d" % maxi(wave_reached, 1)
	if is_instance_valid(level_value_label):
		level_value_label.text = "Lv. %d" % maxi(level_reached, 1)
	if is_instance_valid(enemies_value_label):
		enemies_value_label.text = "%d" % maxi(enemies_defeated, 0)
	if is_instance_valid(best_summary_label):
		best_summary_label.text = "Best: Wave %d  |  Lv. %d  |  %d Defeated" % [
			maxi(best_wave, 1),
			maxi(best_level, 1),
			maxi(best_enemies, 0),
		]

	if is_instance_valid(new_record_label):
		new_record_label.text = new_record_text
		new_record_label.visible = is_new_record
	if is_instance_valid(new_record_badge):
		new_record_badge.visible = is_new_record


func _format_new_record_text(summary: RunStateScript.RunSummary) -> String:
	var beaten: PackedStringArray = PackedStringArray()
	if summary.new_best_wave:
		beaten.append("Wave")
	if summary.new_best_level:
		beaten.append("Level")
	if summary.new_best_enemies_defeated:
		beaten.append("Defeated")
	if beaten.is_empty():
		return "NEW RECORD!"
	return "NEW RECORD! (%s)" % ", ".join(beaten)


func _resolve_node_references() -> void:
	if new_record_badge == null:
		new_record_badge = _find_optional_control("NewRecordBadge")
	if new_record_label == null:
		new_record_label = _find_optional_label("NewRecordLabel")
	if wave_value_label == null:
		wave_value_label = _find_optional_label("WaveValueLabel")
	if level_value_label == null:
		level_value_label = _find_optional_label("LevelValueLabel")
	if enemies_value_label == null:
		enemies_value_label = _find_optional_label("EnemiesValueLabel")
	if best_summary_label == null:
		best_summary_label = _find_optional_label("BestSummaryLabel")
	if retry_button == null:
		retry_button = _find_optional_button("RetryButton")
	if main_menu_button == null:
		main_menu_button = _find_optional_button("MainMenuButton")


func _find_optional_label(node_name: String) -> Label:
	var found: Node = find_child(node_name, true, false)
	if is_instance_valid(found) and found is Label:
		return found as Label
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


func _connect_ui_signals() -> void:
	if is_instance_valid(retry_button) and not retry_button.pressed.is_connected(_on_retry_pressed):
		retry_button.pressed.connect(_on_retry_pressed)
	if is_instance_valid(main_menu_button) and not main_menu_button.pressed.is_connected(_on_main_menu_pressed):
		main_menu_button.pressed.connect(_on_main_menu_pressed)


func _disconnect_ui_signals() -> void:
	if is_instance_valid(retry_button) and retry_button.pressed.is_connected(_on_retry_pressed):
		retry_button.pressed.disconnect(_on_retry_pressed)
	if is_instance_valid(main_menu_button) and main_menu_button.pressed.is_connected(_on_main_menu_pressed):
		main_menu_button.pressed.disconnect(_on_main_menu_pressed)


func _handle_back_request() -> void:
	var current_frame: int = Engine.get_process_frames()
	if current_frame == _last_back_request_frame:
		return
	_last_back_request_frame = current_frame
	_on_main_menu_pressed()


func _on_retry_pressed() -> void:
	_transition_with_reset(gameplay_scene_path)


func _on_main_menu_pressed() -> void:
	_transition_with_reset(main_menu_scene_path)


func _transition_with_reset(target_scene_path: String) -> void:
	if _is_transitioning:
		return
	_is_transitioning = true

	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		run_state.reset_run()
	else:
		var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
		if combat_feedback != null:
			combat_feedback.reset_feedback()

	if target_scene_path.is_empty() or not ResourceLoader.exists(target_scene_path):
		push_warning("GameOver: Target scene '%s' does not exist." % target_scene_path)
		_is_transitioning = false
		return

	if tree == null:
		_is_transitioning = false
		return

	var err: Error = tree.change_scene_to_file(target_scene_path)
	if err != OK:
		push_warning("GameOver: Failed to change scene to '%s' (error %d)." % [target_scene_path, err])
		_is_transitioning = false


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


func _get_combat_feedback() -> CombatFeedbackScript:
	if is_instance_valid(_combat_feedback):
		return _combat_feedback
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var feedback_node: Node = tree.root.get_node_or_null(COMBAT_FEEDBACK_NODE_NAME)
	if is_instance_valid(feedback_node) and feedback_node is CombatFeedbackScript:
		_combat_feedback = feedback_node as CombatFeedbackScript
		return _combat_feedback
	return null
