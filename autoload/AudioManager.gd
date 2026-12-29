extends Node

signal bus_mute_changed(bus_name: StringName, muted: bool)
signal bus_volume_changed(bus_name: StringName, volume_linear: float)

const BUS_MASTER: StringName = &"Master"
const BUS_SFX: StringName = &"SFX"
const BUS_MUSIC: StringName = &"Music"

const SFX_SHOOT: StringName = &"shoot"
const SFX_HIT: StringName = &"hit"
const SFX_ENEMY_EXPLOSION: StringName = &"enemy_explosion"
const SFX_LEVEL_UP: StringName = &"level_up"
const SFX_UPGRADE_SELECT: StringName = &"upgrade_select"
const SFX_PLAYER_DAMAGE: StringName = &"player_damage"

const MUSIC_GAMEPLAY: StringName = &"gameplay"
const MUSIC_MENU: StringName = &"menu"

const DEFAULT_SFX_POOL_SIZE: int = 8
const MIN_SFX_POOL_SIZE: int = 1
const MAX_SFX_POOL_SIZE: int = 16
const DEFAULT_SFX_COOLDOWN_MS: int = 60
const MIN_PITCH_SCALE: float = 0.5
const MAX_PITCH_SCALE: float = 2.0
const MUTED_VOLUME_DB: float = -80.0
const MIN_AUDIBLE_LINEAR_VOLUME: float = 0.0001

const SFX_ASSET_DIR: String = "res://assets/audio/sfx/"
const MUSIC_ASSET_DIR: String = "res://assets/audio/music/"

@export_range(1, 16, 1) var sfx_pool_size: int = DEFAULT_SFX_POOL_SIZE
@export_range(0, 500, 5) var default_sfx_cooldown_ms: int = DEFAULT_SFX_COOLDOWN_MS
@export var sfx_streams: Dictionary[StringName, AudioStream] = {}
@export var music_streams: Dictionary[StringName, AudioStream] = {}

var _sfx_players: Array[AudioStreamPlayer] = []
var _next_sfx_index: int = 0
var _music_player: AudioStreamPlayer = null
var _current_music_id: StringName = &""

var _sfx_cache: Dictionary[StringName, AudioStream] = {}
var _music_cache: Dictionary[StringName, AudioStream] = {}
var _sfx_missing_ids: Dictionary[StringName, bool] = {}
var _music_missing_ids: Dictionary[StringName, bool] = {}
var _last_sfx_play_msec: Dictionary[StringName, int] = {}
var _warned_keys: Dictionary[String, bool] = {}

var _bus_muted_states: Dictionary[StringName, bool] = {}
var _bus_volume_linear: Dictionary[StringName, float] = {}

var _sfx_cooldown_overrides_ms: Dictionary[StringName, int] = {
	SFX_SHOOT: 55,
	SFX_HIT: 50,
	SFX_ENEMY_EXPLOSION: 65,
	SFX_PLAYER_DAMAGE: 70,
	SFX_LEVEL_UP: 0,
	SFX_UPGRADE_SELECT: 0,
}
var _sfx_pitch_jitter_defaults: Dictionary[StringName, float] = {
	SFX_SHOOT: 0.05,
	SFX_HIT: 0.07,
	SFX_ENEMY_EXPLOSION: 0.06,
	SFX_PLAYER_DAMAGE: 0.04,
	SFX_LEVEL_UP: 0.0,
	SFX_UPGRADE_SELECT: 0.0,
}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	# Keep audio responsive during pause states (e.g., UpgradeSelector or pause menu).
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_build_sfx_pool()
	_build_music_player()
	_apply_fallback_audio_state()


func play_sfx(id: StringName, pitch_scale: float = 1.0, pitch_jitter: float = -1.0) -> void:
	if id == &"":
		return

	if _is_effective_bus_muted(BUS_SFX):
		return

	var stream: AudioStream = _resolve_sfx_stream(id)
	if stream == null:
		return

	var now_msec: int = Time.get_ticks_msec()
	var cooldown_ms: int = _get_sfx_cooldown_ms(id)
	if cooldown_ms > 0 and _last_sfx_play_msec.has(id):
		var elapsed_msec: int = now_msec - _last_sfx_play_msec[id]
		if elapsed_msec < cooldown_ms:
			return

	var player: AudioStreamPlayer = _acquire_sfx_player()
	if not is_instance_valid(player):
		return

	_last_sfx_play_msec[id] = now_msec

	var resolved_bus: StringName = _resolve_output_bus(BUS_SFX)
	player.bus = resolved_bus
	player.stream = stream
	player.pitch_scale = _compute_pitch_scale(id, pitch_scale, pitch_jitter)
	player.volume_db = _compute_fallback_volume_db(BUS_SFX, resolved_bus)
	player.play()


func play_music(id: StringName, force_restart: bool = false) -> void:
	if id == &"":
		return

	if not is_instance_valid(_music_player):
		_build_music_player()
	if not is_instance_valid(_music_player):
		return

	if not force_restart and _current_music_id == id and (_music_player.playing or _music_player.stream_paused):
		return

	var stream: AudioStream = _resolve_music_stream(id)
	if stream == null:
		return

	var resolved_bus: StringName = _resolve_output_bus(BUS_MUSIC)
	_current_music_id = id
	_music_player.bus = resolved_bus
	_music_player.stream = stream
	_music_player.volume_db = _compute_music_player_volume_db(resolved_bus)
	_music_player.play()
	_music_player.stream_paused = _should_pause_music_fallback(resolved_bus)


func stop_music() -> void:
	_current_music_id = &""
	if is_instance_valid(_music_player) and (_music_player.playing or _music_player.stream_paused):
		_music_player.stop()


func set_muted(bus: StringName, muted: bool) -> void:
	var target_bus: StringName = _normalize_bus_name(bus)
	_bus_muted_states[target_bus] = muted

	var bus_index: int = AudioServer.get_bus_index(target_bus)
	if bus_index >= 0:
		AudioServer.set_bus_mute(bus_index, muted)
	else:
		_warn_once(
			"missing_bus:%s" % String(target_bus),
			"AudioManager: Audio bus '%s' not found in bus layout; applying fallback mute handling." % String(target_bus)
		)

	_apply_fallback_audio_state()
	bus_mute_changed.emit(target_bus, muted)


func is_muted(bus: StringName) -> bool:
	var target_bus: StringName = _normalize_bus_name(bus)
	var bus_index: int = AudioServer.get_bus_index(target_bus)
	if bus_index >= 0:
		return AudioServer.is_bus_mute(bus_index)
	if _bus_muted_states.has(target_bus):
		return _bus_muted_states[target_bus]
	return false


func set_bus_volume_linear(bus: StringName, volume_linear: float) -> void:
	var target_bus: StringName = _normalize_bus_name(bus)
	var safe_volume: float = 1.0
	if not is_nan(volume_linear) and not is_inf(volume_linear):
		safe_volume = clampf(volume_linear, 0.0, 1.0)

	_bus_volume_linear[target_bus] = safe_volume

	var bus_index: int = AudioServer.get_bus_index(target_bus)
	if bus_index >= 0:
		AudioServer.set_bus_volume_db(bus_index, _linear_to_safe_db(safe_volume))
	else:
		_warn_once(
			"missing_bus:%s" % String(target_bus),
			"AudioManager: Audio bus '%s' not found in bus layout; applying fallback volume handling." % String(target_bus)
		)

	_apply_fallback_audio_state()
	bus_volume_changed.emit(target_bus, safe_volume)


func get_bus_volume_linear(bus: StringName) -> float:
	var target_bus: StringName = _normalize_bus_name(bus)
	var bus_index: int = AudioServer.get_bus_index(target_bus)
	if bus_index >= 0:
		return clampf(db_to_linear(AudioServer.get_bus_volume_db(bus_index)), 0.0, 1.0)
	if _bus_volume_linear.has(target_bus):
		return _bus_volume_linear[target_bus]
	return 1.0


func register_sfx(id: StringName, stream: AudioStream) -> void:
	if id == &"":
		return
	if stream == null:
		_sfx_cache.erase(id)
		return
	_sfx_cache[id] = stream
	_sfx_missing_ids.erase(id)


func register_music(id: StringName, stream: AudioStream) -> void:
	if id == &"":
		return
	if stream == null:
		_music_cache.erase(id)
		return
	_music_cache[id] = stream
	_music_missing_ids.erase(id)


func get_current_music_id() -> StringName:
	return _current_music_id


func refresh_bus_assignments() -> void:
	for bus_name: StringName in _bus_muted_states:
		var bus_index: int = AudioServer.get_bus_index(bus_name)
		if bus_index >= 0:
			AudioServer.set_bus_mute(bus_index, _bus_muted_states[bus_name])

	for bus_name: StringName in _bus_volume_linear:
		var bus_index: int = AudioServer.get_bus_index(bus_name)
		if bus_index >= 0:
			AudioServer.set_bus_volume_db(bus_index, _linear_to_safe_db(_bus_volume_linear[bus_name]))

	var sfx_bus: StringName = _resolve_output_bus(BUS_SFX)
	for player: AudioStreamPlayer in _sfx_players:
		if is_instance_valid(player):
			player.bus = sfx_bus

	if is_instance_valid(_music_player):
		var music_bus: StringName = _resolve_output_bus(BUS_MUSIC)
		_music_player.bus = music_bus

	_apply_fallback_audio_state()


func _build_sfx_pool() -> void:
	if not _sfx_players.is_empty():
		return

	var clamped_size: int = clampi(sfx_pool_size, MIN_SFX_POOL_SIZE, MAX_SFX_POOL_SIZE)
	var sfx_bus: StringName = _resolve_output_bus(BUS_SFX)
	for index: int in range(clamped_size):
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = "SfxPlayer_%d" % index
		player.bus = sfx_bus
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(player)
		_sfx_players.append(player)


func _build_music_player() -> void:
	if is_instance_valid(_music_player):
		return

	var music_player: AudioStreamPlayer = AudioStreamPlayer.new()
	music_player.name = "MusicPlayer"
	music_player.bus = _resolve_output_bus(BUS_MUSIC)
	music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(music_player)
	_music_player = music_player


func _acquire_sfx_player() -> AudioStreamPlayer:
	if _sfx_players.is_empty():
		_build_sfx_pool()
	if _sfx_players.is_empty():
		return null

	var pool_count: int = _sfx_players.size()
	for offset: int in range(pool_count):
		var index: int = (_next_sfx_index + offset) % pool_count
		var candidate: AudioStreamPlayer = _sfx_players[index]
		if is_instance_valid(candidate) and not candidate.playing:
			_next_sfx_index = (index + 1) % pool_count
			return candidate

	# All channels are busy: steal the next round-robin channel to keep channel count bounded.
	var stolen: AudioStreamPlayer = _sfx_players[_next_sfx_index]
	_next_sfx_index = (_next_sfx_index + 1) % pool_count
	if is_instance_valid(stolen):
		stolen.stop()
		return stolen
	return null


func _resolve_sfx_stream(id: StringName) -> AudioStream:
	if _sfx_cache.has(id):
		return _sfx_cache[id]

	if sfx_streams.has(id):
		var exported_stream: AudioStream = sfx_streams[id]
		if exported_stream != null:
			_sfx_cache[id] = exported_stream
			return exported_stream

	if _sfx_missing_ids.has(id):
		return null

	var id_str: String = String(id)
	var candidate_paths: Array[String] = [
		"%s%s.wav" % [SFX_ASSET_DIR, id_str],
		"%s%s.ogg" % [SFX_ASSET_DIR, id_str],
	]
	var loaded_stream: AudioStream = _load_first_existing_stream(candidate_paths)
	if loaded_stream != null:
		_sfx_cache[id] = loaded_stream
		return loaded_stream

	_sfx_missing_ids[id] = true
	_warn_once(
		"missing_sfx:%s" % id_str,
		"AudioManager: SFX '%s' is not assigned and no asset was found at '%s%s.{wav,ogg}'; skipping playback."
		% [id_str, SFX_ASSET_DIR, id_str]
	)
	return null


func _resolve_music_stream(id: StringName) -> AudioStream:
	if _music_cache.has(id):
		return _music_cache[id]

	if music_streams.has(id):
		var exported_stream: AudioStream = music_streams[id]
		if exported_stream != null:
			_music_cache[id] = exported_stream
			return exported_stream

	if _music_missing_ids.has(id):
		return null

	var id_str: String = String(id)
	var candidate_paths: Array[String] = [
		"%s%s.ogg" % [MUSIC_ASSET_DIR, id_str],
		"%s%s.wav" % [MUSIC_ASSET_DIR, id_str],
	]
	var loaded_stream: AudioStream = _load_first_existing_stream(candidate_paths)
	if loaded_stream != null:
		_music_cache[id] = loaded_stream
		return loaded_stream

	_music_missing_ids[id] = true
	_warn_once(
		"missing_music:%s" % id_str,
		"AudioManager: Music track '%s' is not assigned and no asset was found at '%s%s.{ogg,wav}'; skipping playback."
		% [id_str, MUSIC_ASSET_DIR, id_str]
	)
	return null


func _load_first_existing_stream(candidate_paths: Array[String]) -> AudioStream:
	for path: String in candidate_paths:
		if not ResourceLoader.exists(path):
			continue
		var loaded: Resource = ResourceLoader.load(path)
		if loaded is AudioStream:
			return loaded as AudioStream
		_warn_once(
			"invalid_stream:%s" % path,
			"AudioManager: Resource at '%s' is not an AudioStream." % path
		)
	return null


func _get_sfx_cooldown_ms(id: StringName) -> int:
	if _sfx_cooldown_overrides_ms.has(id):
		return maxi(_sfx_cooldown_overrides_ms[id], 0)
	return maxi(default_sfx_cooldown_ms, 0)


func _compute_pitch_scale(id: StringName, base_pitch: float, pitch_jitter: float) -> float:
	var safe_base: float = base_pitch
	if is_nan(safe_base) or is_inf(safe_base) or safe_base <= 0.0:
		safe_base = 1.0

	var effective_jitter: float = pitch_jitter
	if effective_jitter < 0.0:
		effective_jitter = _sfx_pitch_jitter_defaults[id] if _sfx_pitch_jitter_defaults.has(id) else 0.0
	if is_nan(effective_jitter) or is_inf(effective_jitter):
		effective_jitter = 0.0

	var final_pitch: float = safe_base
	if effective_jitter > 0.0:
		var clamped_jitter: float = minf(effective_jitter, 0.5)
		final_pitch = safe_base + _rng.randf_range(-clamped_jitter, clamped_jitter)

	return clampf(final_pitch, MIN_PITCH_SCALE, MAX_PITCH_SCALE)


func _normalize_bus_name(bus: StringName) -> StringName:
	if bus == &"":
		return BUS_MASTER
	return bus


func _resolve_output_bus(preferred_bus: StringName) -> StringName:
	var target_bus: StringName = _normalize_bus_name(preferred_bus)
	if AudioServer.get_bus_index(target_bus) >= 0:
		return target_bus

	if target_bus != BUS_MASTER:
		_warn_once(
			"missing_bus:%s" % String(target_bus),
			"AudioManager: Audio bus '%s' not found in bus layout; falling back to '%s'."
			% [String(target_bus), String(BUS_MASTER)]
		)

	if AudioServer.get_bus_index(BUS_MASTER) >= 0:
		return BUS_MASTER
	if AudioServer.bus_count > 0:
		return StringName(AudioServer.get_bus_name(0))
	return BUS_MASTER


func _is_effective_bus_muted(bus: StringName) -> bool:
	if is_muted(BUS_MASTER):
		return true
	return is_muted(bus)


func _compute_fallback_volume_db(logical_bus: StringName, resolved_bus: StringName) -> float:
	if logical_bus == resolved_bus:
		return 0.0
	if _is_effective_bus_muted(logical_bus):
		return MUTED_VOLUME_DB
	var linear_volume: float = _bus_volume_linear[logical_bus] if _bus_volume_linear.has(logical_bus) else 1.0
	return _linear_to_safe_db(linear_volume)


func _compute_music_player_volume_db(resolved_bus: StringName) -> float:
	return _compute_fallback_volume_db(BUS_MUSIC, resolved_bus)


func _should_pause_music_fallback(resolved_bus: StringName) -> bool:
	return resolved_bus != BUS_MUSIC and _is_effective_bus_muted(BUS_MUSIC)


func _apply_fallback_audio_state() -> void:
	if is_instance_valid(_music_player):
		var resolved_music_bus: StringName = _resolve_output_bus(BUS_MUSIC)
		_music_player.bus = resolved_music_bus
		_music_player.volume_db = _compute_music_player_volume_db(resolved_music_bus)
		_music_player.stream_paused = _should_pause_music_fallback(resolved_music_bus)

	var resolved_sfx_bus: StringName = _resolve_output_bus(BUS_SFX)
	var sfx_volume_db: float = _compute_fallback_volume_db(BUS_SFX, resolved_sfx_bus)
	var sfx_muted: bool = _is_effective_bus_muted(BUS_SFX)
	for player: AudioStreamPlayer in _sfx_players:
		if not is_instance_valid(player):
			continue
		player.bus = resolved_sfx_bus
		player.volume_db = sfx_volume_db
		if sfx_muted and player.playing and resolved_sfx_bus != BUS_SFX:
			player.stop()


func _linear_to_safe_db(volume_linear: float) -> float:
	if volume_linear <= MIN_AUDIBLE_LINEAR_VOLUME:
		return MUTED_VOLUME_DB
	return linear_to_db(clampf(volume_linear, MIN_AUDIBLE_LINEAR_VOLUME, 1.0))


func _warn_once(key: String, message: String) -> void:
	if _warned_keys.has(key):
		return
	_warned_keys[key] = true
	push_warning(message)
