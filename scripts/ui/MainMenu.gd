extends Control

const RunStateScript = preload("res://scripts/core/RunState.gd")
const AudioManagerScript = preload("res://autoload/AudioManager.gd")
const CombatFeedbackScript = preload("res://autoload/CombatFeedback.gd")

const RUN_STATE_NODE_NAME: String = "RunState"
const AUDIO_MANAGER_NODE_NAME: String = "AudioManager"
const COMBAT_FEEDBACK_NODE_NAME: String = "CombatFeedback"
const DEFAULT_GAMEPLAY_SCENE_PATH: String = "res://scenes/main/Main.tscn"

@export_file("*.tscn") var gameplay_scene_path: String = DEFAULT_GAMEPLAY_SCENE_PATH

@export var best_wave_label: Label = null
@export var best_level_label: Label = null
@export var best_enemies_label: Label = null
@export var play_button: Button = null
@export var audio_mute_toggle: BaseButton = null
@export var haptics_toggle: BaseButton = null
@export var quit_button: Button = null

var _run_state: RunStateScript = null
var _audio_manager: AudioManagerScript = null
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
	_connect_autoload_signals()
	_configure_platform_controls()
	refresh_records()
	sync_settings_ui()


func _exit_tree() -> void:
	_disconnect_ui_signals()
	_disconnect_autoload_signals()
	_run_state = null
	_audio_manager = null
	_combat_feedback = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		var current_frame: int = Engine.get_process_frames()
		if current_frame == _last_back_request_frame:
			return
		_last_back_request_frame = current_frame
		_request_quit()


func refresh_records() -> void:
	var best_wave: int = SaveSystem.DEFAULT_BEST_WAVE
	var best_level: int = SaveSystem.DEFAULT_BEST_LEVEL
	var best_enemies: int = SaveSystem.DEFAULT_BEST_ENEMIES_DEFEATED

	var run_state: RunStateScript = _get_run_state()
	if run_state != null:
		best_wave = maxi(run_state.best_wave, SaveSystem.MIN_BEST_WAVE)
		best_level = maxi(run_state.best_level, SaveSystem.MIN_BEST_LEVEL)
		best_enemies = maxi(run_state.best_enemies_defeated, SaveSystem.MIN_BEST_ENEMIES_DEFEATED)
	else:
		var saved: Dictionary[String, int] = SaveSystem.load_data()
		if saved.has(SaveSystem.KEY_BEST_WAVE):
			best_wave = saved[SaveSystem.KEY_BEST_WAVE]
		if saved.has(SaveSystem.KEY_BEST_LEVEL):
			best_level = saved[SaveSystem.KEY_BEST_LEVEL]
		if saved.has(SaveSystem.KEY_BEST_ENEMIES_DEFEATED):
			best_enemies = saved[SaveSystem.KEY_BEST_ENEMIES_DEFEATED]

	if is_instance_valid(best_wave_label):
		best_wave_label.text = "Best Wave\n%d" % best_wave
	if is_instance_valid(best_level_label):
		best_level_label.text = "Best Level\n%d" % best_level
	if is_instance_valid(best_enemies_label):
		best_enemies_label.text = "Best Defeated\n%d" % best_enemies


func sync_settings_ui() -> void:
	if is_instance_valid(audio_mute_toggle):
		audio_mute_toggle.set_pressed_no_signal(_get_current_audio_muted())

	if is_instance_valid(haptics_toggle):
		haptics_toggle.set_pressed_no_signal(_get_current_haptics_enabled())


func _resolve_node_references() -> void:
	if best_wave_label == null:
		best_wave_label = _find_optional_label("BestWaveLabel")
	if best_level_label == null:
		best_level_label = _find_optional_label("BestLevelLabel")
	if best_enemies_label == null:
		best_enemies_label = _find_optional_label("BestEnemiesLabel")
	if play_button == null:
		play_button = _find_optional_button("PlayButton")
	if audio_mute_toggle == null:
		audio_mute_toggle = _find_optional_base_button("AudioMuteToggle")
	if haptics_toggle == null:
		haptics_toggle = _find_optional_base_button("HapticsToggle")
	if quit_button == null:
		quit_button = _find_optional_button("QuitButton")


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


func _find_optional_base_button(node_name: String) -> BaseButton:
	var found: Node = find_child(node_name, true, false)
	if is_instance_valid(found) and found is BaseButton:
		return found as BaseButton
	return null


func _configure_platform_controls() -> void:
	if OS.has_feature("web") and is_instance_valid(quit_button):
		quit_button.visible = false


func _connect_ui_signals() -> void:
	if is_instance_valid(play_button) and not play_button.pressed.is_connected(_on_play_pressed):
		play_button.pressed.connect(_on_play_pressed)
	if is_instance_valid(audio_mute_toggle) and not audio_mute_toggle.toggled.is_connected(_on_audio_mute_toggled):
		audio_mute_toggle.toggled.connect(_on_audio_mute_toggled)
	if is_instance_valid(haptics_toggle) and not haptics_toggle.toggled.is_connected(_on_haptics_toggled):
		haptics_toggle.toggled.connect(_on_haptics_toggled)
	if is_instance_valid(quit_button) and not quit_button.pressed.is_connected(_on_quit_pressed):
		quit_button.pressed.connect(_on_quit_pressed)


func _disconnect_ui_signals() -> void:
	if is_instance_valid(play_button) and play_button.pressed.is_connected(_on_play_pressed):
		play_button.pressed.disconnect(_on_play_pressed)
	if is_instance_valid(audio_mute_toggle) and audio_mute_toggle.toggled.is_connected(_on_audio_mute_toggled):
		audio_mute_toggle.toggled.disconnect(_on_audio_mute_toggled)
	if is_instance_valid(haptics_toggle) and haptics_toggle.toggled.is_connected(_on_haptics_toggled):
		haptics_toggle.toggled.disconnect(_on_haptics_toggled)
	if is_instance_valid(quit_button) and quit_button.pressed.is_connected(_on_quit_pressed):
		quit_button.pressed.disconnect(_on_quit_pressed)


func _connect_autoload_signals() -> void:
	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null and not audio_manager.bus_mute_changed.is_connected(_on_audio_bus_mute_changed):
		audio_manager.bus_mute_changed.connect(_on_audio_bus_mute_changed)

	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null and not combat_feedback.haptics_enabled_changed.is_connected(_on_haptics_enabled_changed):
		combat_feedback.haptics_enabled_changed.connect(_on_haptics_enabled_changed)


func _disconnect_autoload_signals() -> void:
	if is_instance_valid(_audio_manager) and _audio_manager.bus_mute_changed.is_connected(_on_audio_bus_mute_changed):
		_audio_manager.bus_mute_changed.disconnect(_on_audio_bus_mute_changed)
	if is_instance_valid(_combat_feedback) and _combat_feedback.haptics_enabled_changed.is_connected(_on_haptics_enabled_changed):
		_combat_feedback.haptics_enabled_changed.disconnect(_on_haptics_enabled_changed)


func _on_play_pressed() -> void:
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

	if gameplay_scene_path.is_empty() or not ResourceLoader.exists(gameplay_scene_path):
		push_warning("MainMenu: Gameplay scene '%s' does not exist." % gameplay_scene_path)
		_is_transitioning = false
		return

	if tree == null:
		_is_transitioning = false
		return

	var err: Error = tree.change_scene_to_file(gameplay_scene_path)
	if err != OK:
		push_warning("MainMenu: Failed to open gameplay scene '%s' (error %d)." % [gameplay_scene_path, err])
		_is_transitioning = false


func _on_audio_mute_toggled(toggled_on: bool) -> void:
	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		audio_manager.set_muted(AudioManagerScript.BUS_MASTER, toggled_on)
	else:
		var master_index: int = AudioServer.get_bus_index(AudioManagerScript.BUS_MASTER)
		if master_index >= 0:
			AudioServer.set_bus_mute(master_index, toggled_on)
		elif AudioServer.bus_count > 0:
			AudioServer.set_bus_mute(0, toggled_on)
		else:
			push_warning("MainMenu: AudioManager autoload and AudioServer buses are unavailable.")

	SaveSystem.save_settings(toggled_on, _get_current_haptics_enabled())


func _on_haptics_toggled(toggled_on: bool) -> void:
	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null:
		combat_feedback.set_haptics_enabled(toggled_on)
	else:
		push_warning("MainMenu: CombatFeedback autoload is unavailable; haptics preference saved only.")

	SaveSystem.save_settings(_get_current_audio_muted(), toggled_on)


func _on_audio_bus_mute_changed(bus_name: StringName, muted: bool) -> void:
	if bus_name == AudioManagerScript.BUS_MASTER and is_instance_valid(audio_mute_toggle):
		audio_mute_toggle.set_pressed_no_signal(muted)


func _on_haptics_enabled_changed(enabled: bool) -> void:
	if is_instance_valid(haptics_toggle):
		haptics_toggle.set_pressed_no_signal(enabled)


func _on_quit_pressed() -> void:
	_request_quit()


func _request_quit() -> void:
	if _is_transitioning or OS.has_feature("web"):
		return
	_is_transitioning = true

	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
		tree.quit()
	else:
		_is_transitioning = false


func _get_current_audio_muted() -> bool:
	var audio_manager: AudioManagerScript = _get_audio_manager()
	if audio_manager != null:
		return audio_manager.is_muted(AudioManagerScript.BUS_MASTER)

	var master_index: int = AudioServer.get_bus_index(AudioManagerScript.BUS_MASTER)
	if master_index >= 0:
		return AudioServer.is_bus_mute(master_index)

	var saved: Dictionary[String, bool] = SaveSystem.load_settings()
	if saved.has(SaveSystem.KEY_AUDIO_MUTED):
		return saved[SaveSystem.KEY_AUDIO_MUTED]
	return SaveSystem.DEFAULT_AUDIO_MUTED


func _get_current_haptics_enabled() -> bool:
	var combat_feedback: CombatFeedbackScript = _get_combat_feedback()
	if combat_feedback != null:
		return combat_feedback.is_haptics_enabled()

	var saved: Dictionary[String, bool] = SaveSystem.load_settings()
	if saved.has(SaveSystem.KEY_HAPTICS_ENABLED):
		return saved[SaveSystem.KEY_HAPTICS_ENABLED]
	return SaveSystem.DEFAULT_HAPTICS_ENABLED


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


func _get_audio_manager() -> AudioManagerScript:
	if is_instance_valid(_audio_manager):
		return _audio_manager
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var audio_node: Node = tree.root.get_node_or_null(AUDIO_MANAGER_NODE_NAME)
	if is_instance_valid(audio_node) and audio_node is AudioManagerScript:
		_audio_manager = audio_node as AudioManagerScript
		return _audio_manager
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
