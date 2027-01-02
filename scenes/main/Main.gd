extends Node2D

const RunStateScript = preload("res://scripts/core/RunState.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")
const PlayerScript = preload("res://scenes/gameplay/Player.gd")
const WaveManagerScript = preload("res://scenes/main/WaveManager.gd")
const HudScript = preload("res://scripts/ui/HUD.gd")
const UpgradeSelectorScript = preload("res://scripts/ui/UpgradeSelector.gd")

const RUN_STATE_NODE_NAME: String = "RunState"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"
const DEFAULT_GAME_OVER_SCENE_PATH: String = "res://scenes/ui/GameOver.tscn"
const DEFAULT_MAIN_MENU_SCENE_PATH: String = "res://scenes/ui/MainMenu.tscn"

@export_file("*.tscn") var game_over_scene_path: String = DEFAULT_GAME_OVER_SCENE_PATH
@export_file("*.tscn") var main_menu_scene_path: String = DEFAULT_MAIN_MENU_SCENE_PATH

@export var player: Area2D = null
@export var wave_manager: Node2D = null
@export var hud: CanvasLayer = null
@export var upgrade_selector: CanvasLayer = null

var _run_state: RunStateScript = null
var _combat_feedback: CombatFeedbackScript = null
var _player_controller: PlayerScript = null
var _wave_manager_controller: WaveManagerScript = null
var _hud_controller: HudScript = null
var _upgrade_selector_controller: UpgradeSelectorScript = null

var _is_manually_paused: bool = false
var _is_transitioning_out: bool = false
var _last_back_request_frame: int = -1


func _ready() -> void:
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.quit_on_go_back = false
		tree.paused = false

	_resolve_scene_nodes()
	_connect_scene_signals()

	if is_instance_valid(_hud_controller):
		_hud_controller.set_pause_state(false)
		_hud_controller.set_pause_button_enabled(not _is_upgrade_selector_open())


func _exit_tree() -> void:
	var selector_was_open: bool = _is_upgrade_selector_open()
	var should_unpause: bool = _is_manually_paused or _is_transitioning_out
	_disconnect_scene_signals()
	_is_manually_paused = false
	_is_transitioning_out = false
	if should_unpause and not selector_was_open:
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false
	_run_state = null
	_combat_feedback = null


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_handle_back_request()
		NOTIFICATION_APPLICATION_PAUSED:
			_pause_for_background()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if _is_mobile_platform():
				_pause_for_background()


func pause_game() -> void:
	if _is_transitioning_out or _is_manually_paused or _is_upgrade_selector_open():
		return

	var tree: SceneTree = get_tree()
	if tree == null:
		return

	_is_manually_paused = true
	tree.paused = true
	if is_instance_valid(_hud_controller):
		_hud_controller.set_pause_state(true)


func resume_game() -> void:
	if _is_transitioning_out or not _is_manually_paused:
		return

	_is_manually_paused = false
	if is_instance_valid(_hud_controller):
		_hud_controller.set_pause_state(false)

	if not _is_upgrade_selector_open():
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _handle_back_request() -> void:
	var current_frame: int = Engine.get_process_frames()
	if current_frame == _last_back_request_frame:
		return
	_last_back_request_frame = current_frame

	if _is_transitioning_out:
		return
	if _is_upgrade_selector_open():
		# Do not dismiss mandatory level-up choice or stack pause overlay on top of it.
		return

	if _is_manually_paused:
		resume_game()
	else:
		pause_game()


func _pause_for_background() -> void:
	if _is_transitioning_out or _is_manually_paused or _is_upgrade_selector_open():
		return
	pause_game()


func _is_mobile_platform() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile")


func _is_upgrade_selector_open() -> bool:
	if is_instance_valid(_upgrade_selector_controller):
		return _upgrade_selector_controller.is_open()
	return false


func _resolve_scene_nodes() -> void:
	if player == null:
		var found_player: Node = get_node_or_null("Player")
		if is_instance_valid(found_player) and found_player is Area2D:
			player = found_player as Area2D
	if is_instance_valid(player) and player is PlayerScript:
		_player_controller = player as PlayerScript

	if wave_manager == null:
		var found_wave_manager: Node = get_node_or_null("WaveManager")
		if is_instance_valid(found_wave_manager) and found_wave_manager is Node2D:
			wave_manager = found_wave_manager as Node2D
	if is_instance_valid(wave_manager) and wave_manager is WaveManagerScript:
		_wave_manager_controller = wave_manager as WaveManagerScript

	if hud == null:
		var found_hud: Node = get_node_or_null("HUD")
		if is_instance_valid(found_hud) and found_hud is CanvasLayer:
			hud = found_hud as CanvasLayer
	if is_instance_valid(hud) and hud is HudScript:
		_hud_controller = hud as HudScript

	if upgrade_selector == null:
		var found_selector: Node = get_node_or_null("UpgradeSelector")
		if is_instance_valid(found_selector) and found_selector is CanvasLayer:
			upgrade_selector = found_selector as CanvasLayer
	if is_instance_valid(upgrade_selector) and upgrade_selector is UpgradeSelectorScript:
		_upgrade_selector_controller = upgrade_selector as UpgradeSelectorScript


func _connect_scene_signals() -> void:
	if is_instance_valid(_player_controller):
		if not _player_controller.died.is_connected(_on_player_died):
			_player_controller.died.connect(_on_player_died)

	if is_instance_valid(_wave_manager_controller):
		if not _wave_manager_controller.lose_line_reached.is_connected(_on_lose_line_reached):
			_wave_manager_controller.lose_line_reached.connect(_on_lose_line_reached)

	if is_instance_valid(_hud_controller):
		if not _hud_controller.pause_requested.is_connected(_on_hud_pause_requested):
			_hud_controller.pause_requested.connect(_on_hud_pause_requested)
		if not _hud_controller.resume_requested.is_connected(_on_hud_resume_requested):
			_hud_controller.resume_requested.connect(_on_hud_resume_requested)
		if not _hud_controller.restart_requested.is_connected(_on_hud_restart_requested):
			_hud_controller.restart_requested.connect(_on_hud_restart_requested)
		if not _hud_controller.main_menu_requested.is_connected(_on_hud_main_menu_requested):
			_hud_controller.main_menu_requested.connect(_on_hud_main_menu_requested)
		if not _hud_controller.back_requested.is_connected(_on_hud_back_requested):
			_hud_controller.back_requested.connect(_on_hud_back_requested)

	if is_instance_valid(_upgrade_selector_controller):
		if not _upgrade_selector_controller.opened.is_connected(_on_upgrade_selector_opened):
			_upgrade_selector_controller.opened.connect(_on_upgrade_selector_opened)
		if not _upgrade_selector_controller.closed.is_connected(_on_upgrade_selector_closed):
			_upgrade_selector_controller.closed.connect(_on_upgrade_selector_closed)


func _disconnect_scene_signals() -> void:
	if is_instance_valid(_player_controller):
		if _player_controller.died.is_connected(_on_player_died):
			_player_controller.died.disconnect(_on_player_died)
	_player_controller = null

	if is_instance_valid(_wave_manager_controller):
		if _wave_manager_controller.lose_line_reached.is_connected(_on_lose_line_reached):
			_wave_manager_controller.lose_line_reached.disconnect(_on_lose_line_reached)
	_wave_manager_controller = null

	if is_instance_valid(_hud_controller):
		if _hud_controller.pause_requested.is_connected(_on_hud_pause_requested):
			_hud_controller.pause_requested.disconnect(_on_hud_pause_requested)
		if _hud_controller.resume_requested.is_connected(_on_hud_resume_requested):
			_hud_controller.resume_requested.disconnect(_on_hud_resume_requested)
		if _hud_controller.restart_requested.is_connected(_on_hud_restart_requested):
			_hud_controller.restart_requested.disconnect(_on_hud_restart_requested)
		if _hud_controller.main_menu_requested.is_connected(_on_hud_main_menu_requested):
			_hud_controller.main_menu_requested.disconnect(_on_hud_main_menu_requested)
		if _hud_controller.back_requested.is_connected(_on_hud_back_requested):
			_hud_controller.back_requested.disconnect(_on_hud_back_requested)
	_hud_controller = null

	if is_instance_valid(_upgrade_selector_controller):
		if _upgrade_selector_controller.opened.is_connected(_on_upgrade_selector_opened):
			_upgrade_selector_controller.opened.disconnect(_on_upgrade_selector_opened)
		if _upgrade_selector_controller.closed.is_connected(_on_upgrade_selector_closed):
			_upgrade_selector_controller.closed.disconnect(_on_upgrade_selector_closed)
	_upgrade_selector_controller = null


func _on_player_died() -> void:
	_trigger_game_over()


func _on_lose_line_reached() -> void:
	_trigger_game_over()


func _on_hud_pause_requested() -> void:
	pause_game()


func _on_hud_resume_requested() -> void:
	resume_game()


func _on_hud_back_requested() -> void:
	_handle_back_request()


func _on_hud_restart_requested() -> void:
	if _is_transitioning_out:
		return
	_is_transitioning_out = true
	_clear_active_overlays_and_pause()

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		run_state.finalize_run()
		run_state.reset_run()
	else:
		var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
		if combat_feedback != null:
			combat_feedback.reset_feedback()

	call_deferred("_reload_current_scene_safe")


func _on_hud_main_menu_requested() -> void:
	if _is_transitioning_out:
		return
	_is_transitioning_out = true
	_clear_active_overlays_and_pause()

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		run_state.finalize_run()
		run_state.reset_run()
	else:
		var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
		if combat_feedback != null:
			combat_feedback.reset_feedback()

	call_deferred("_change_scene_safe", main_menu_scene_path)


func _on_upgrade_selector_opened(_target_level: int) -> void:
	if _is_manually_paused:
		_is_manually_paused = false
		if is_instance_valid(_hud_controller):
			_hud_controller.set_pause_state(false)
	if is_instance_valid(_hud_controller):
		_hud_controller.set_pause_button_enabled(false)


func _on_upgrade_selector_closed() -> void:
	if is_instance_valid(_hud_controller) and not _is_transitioning_out:
		_hud_controller.set_pause_button_enabled(true)
	if not _is_manually_paused and not _is_transitioning_out:
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _trigger_game_over() -> void:
	if _is_transitioning_out:
		return
	_is_transitioning_out = true
	_clear_active_overlays_and_pause()

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		run_state.finalize_run()

	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null:
		combat_feedback.reset_feedback()

	call_deferred("_change_scene_safe", game_over_scene_path)


func _clear_active_overlays_and_pause() -> void:
	_is_manually_paused = false
	if is_instance_valid(_upgrade_selector_controller):
		_upgrade_selector_controller.close()
	if is_instance_valid(_hud_controller):
		_hud_controller.set_pause_state(false)
		_hud_controller.set_pause_button_enabled(false)
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = true


func _reload_current_scene_safe() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		_is_transitioning_out = false
		return

	tree.paused = false
	var err: Error = tree.reload_current_scene()
	if err != OK:
		push_warning("Main: Failed to reload gameplay scene (error %d)." % err)
		_is_transitioning_out = false
		if is_instance_valid(_hud_controller):
			_hud_controller.set_pause_button_enabled(not _is_upgrade_selector_open())


func _change_scene_safe(target_path: String) -> void:
	var tree: SceneTree = get_tree()
	if target_path.is_empty() or not ResourceLoader.exists(target_path):
		push_warning("Main: Target scene '%s' does not exist." % target_path)
		if tree != null:
			tree.paused = false
		_is_transitioning_out = false
		if is_instance_valid(_hud_controller):
			_hud_controller.set_pause_button_enabled(not _is_upgrade_selector_open())
		return

	if tree == null:
		_is_transitioning_out = false
		return

	tree.paused = false
	var err: Error = tree.change_scene_to_file(target_path)
	if err != OK:
		push_warning("Main: Failed to change scene to '%s' (error %d)." % [target_path, err])
		_is_transitioning_out = false
		if is_instance_valid(_hud_controller):
			_hud_controller.set_pause_button_enabled(not _is_upgrade_selector_open())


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
