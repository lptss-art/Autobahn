class_name SoundManager
extends Node

const SAMPLE_RATE := 22050
const POOL_SIZE := 6
const DELIVERY_COOLDOWN_MS := 220
const DELIVERY_PITCH_RATIOS := [1.0, 1.12246, 1.25992, 1.49831, 1.68179]

var muted: bool = false
var clips: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _last_delivery_ms: int = 0
var _delivery_step: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	init_sounds()
	_ensure_players()


func _ensure_players() -> void:
	if not _players.is_empty():
		return
	for _i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		add_child(p)
		_players.append(p)


func init_sounds() -> void:
	if not clips.is_empty():
		return
	clips["tick"] = _make_tone_wav(480.0, 0.065, 0.008, 0.36, 0.12)
	clips["commit_ground"] = _make_chord_wav([523.25, 659.25], [0.0, 0.055], 0.18, 0.34)
	clips["commit_bridge"] = _make_chord_wav([659.25, 783.99], [0.0, 0.055], 0.21, 0.34)
	clips["erase"] = _make_brush_wav(0.15, 329.63, 246.94, 0.14)
	clips["elev_0"] = _make_tone_wav(261.63, 0.11, 0.012, 0.38, 0.14)
	clips["elev_1"] = _make_tone_wav(392.00, 0.11, 0.012, 0.38, 0.14)
	clips["elev_2"] = _make_tone_wav(523.25, 0.11, 0.012, 0.36, 0.14)
	clips["undo"] = _make_tone_wav(293.66, 0.085, 0.010, 0.36, 0.14)
	clips["redo"] = _make_tone_wav(349.23, 0.085, 0.010, 0.36, 0.14)
	clips["invalid"] = _make_brush_wav(0.14, 196.0, 164.81, 0.06)
	clips["ui_click"] = _make_tone_wav(640.0, 0.05, 0.008, 0.30, 0.10)
	clips["sim_start"] = _make_chord_wav([392.00, 523.25], [0.0, 0.08], 0.24, 0.36)
	clips["deliver"] = _make_tone_wav(523.25, 0.095, 0.010, 0.30, 0.14)
	clips["success_1"] = _make_chord_wav([523.25, 659.25, 783.99], [0.0, 0.09, 0.18], 0.34, 0.34)
	clips["success_3"] = _make_chord_wav([523.25, 659.25, 783.99, 1046.50], [0.0, 0.085, 0.17, 0.26], 0.38, 0.32)
	clips["jam_unconnected"] = _make_chord_wav([329.63, 261.63], [0.0, 0.11], 0.24, 0.34)
	clips["jam_gridlock"] = _make_chord_wav([293.66, 220.00], [0.0, 0.12], 0.28, 0.34)


func set_muted(val: bool) -> void:
	muted = val
	if muted:
		for p in _players:
			if is_instance_valid(p) and p.playing:
				p.stop()


func play_pencil_tick() -> void:
	_play_clip("tick", -16.0, _rng.randf_range(0.96, 1.04))


func play_road_commit(has_bridge: bool) -> void:
	_play_clip("commit_bridge" if has_bridge else "commit_ground", -13.0, 1.0)


func play_erase() -> void:
	_play_clip("erase", -14.0, _rng.randf_range(0.97, 1.03))


func play_elevation(elev: int) -> void:
	match elev:
		1:
			_play_clip("elev_1", -16.0, 1.0)
		2:
			_play_clip("elev_2", -16.0, 1.0)
		_:
			_play_clip("elev_0", -16.0, 1.0)


func play_undo() -> void:
	_play_clip("undo", -16.0, 1.0)


func play_redo() -> void:
	_play_clip("redo", -16.0, 1.0)


func play_invalid() -> void:
	_play_clip("invalid", -14.0, 1.0)


func play_ui_click() -> void:
	_play_clip("ui_click", -18.0, 1.0)


func play_sim_start() -> void:
	_play_clip("sim_start", -13.0, 1.0)


func play_car_delivered() -> void:
	if muted:
		return
	var now := Time.get_ticks_msec()
	if now - _last_delivery_ms < DELIVERY_COOLDOWN_MS:
		return
	_last_delivery_ms = now
	var pitch := float(DELIVERY_PITCH_RATIOS[_delivery_step % DELIVERY_PITCH_RATIOS.size()])
	_delivery_step += 1
	_play_clip("deliver", -22.0, pitch)


func play_success(stars: int) -> void:
	_play_clip("success_3" if stars >= 3 else "success_1", -11.0, 1.0)


func play_jam(is_unconnected: bool) -> void:
	_play_clip("jam_unconnected" if is_unconnected else "jam_gridlock", -13.0, 1.0)


func _play_clip(clip_name: String, volume_db: float, pitch_scale: float) -> void:
	if muted or not clips.has(clip_name):
		return
	if not is_inside_tree():
		return
	_ensure_players()
	if _players.is_empty():
		return
	var p := _players[_next_player % _players.size()]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = clips[clip_name]
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	p.play()


func _make_tone_wav(freq: float, dur: float, attack: float, amp: float, harmonic2: float) -> AudioStreamWAV:
	var n := maxi(64, int(round(dur * float(SAMPLE_RATE))))
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var atk_samples := maxf(1.0, attack * float(SAMPLE_RATE))

	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := 1.0
		if float(i) < atk_samples:
			env = 0.5 - 0.5 * cos(PI * float(i) / atk_samples)
		var norm := float(i) / float(n)
		var decay := exp(-4.8 * norm) * (1.0 - norm * norm * norm)
		var phase := TAU * freq * t
		var raw := sin(phase) + harmonic2 * sin(phase * 2.0)
		var norm_scale := 1.0 / (1.0 + harmonic2)
		var val := clampf(raw * norm_scale * env * decay * amp, -0.88, 0.88)
		bytes.encode_s16(i * 2, int(round(val * 32767.0)))

	return _build_wav(bytes)


func _make_chord_wav(freqs: Array[float], offsets: Array[float], note_dur: float, amp: float) -> AudioStreamWAV:
	var max_end := note_dur
	for off in offsets:
		max_end = maxf(max_end, float(off) + note_dur)
	var n := maxi(128, int(round(max_end * float(SAMPLE_RATE))))
	var mix := PackedFloat32Array()
	mix.resize(n)
	mix.fill(0.0)

	var atk_samples := maxf(1.0, 0.015 * float(SAMPLE_RATE))
	var note_samples := maxf(1.0, note_dur * float(SAMPLE_RATE))
	var per_note_amp := amp / sqrt(maxf(1.0, float(freqs.size())))

	for idx in range(freqs.size()):
		var freq := float(freqs[idx])
		var start_s := int(round(float(offsets[idx]) * float(SAMPLE_RATE)))
		var end_s := mini(n, start_s + int(note_samples))
		for i in range(start_s, end_s):
			var local_i := float(i - start_s)
			var t := local_i / float(SAMPLE_RATE)
			var env := 1.0
			if local_i < atk_samples:
				env = 0.5 - 0.5 * cos(PI * local_i / atk_samples)
			var norm := local_i / note_samples
			var decay := exp(-4.2 * norm) * (1.0 - norm * norm)
			var phase := TAU * freq * t
			var raw := (sin(phase) + 0.16 * sin(phase * 2.0)) / 1.16
			mix[i] += raw * env * decay * per_note_amp

	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var val := clampf(mix[i], -0.88, 0.88)
		bytes.encode_s16(i * 2, int(round(val * 32767.0)))
	return _build_wav(bytes)


func _make_brush_wav(dur: float, start_freq: float, end_freq: float, noise_amp: float) -> AudioStreamWAV:
	var n := maxi(64, int(round(dur * float(SAMPLE_RATE))))
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	var atk_samples := maxf(1.0, 0.014 * float(SAMPLE_RATE))
	var lp := 0.0
	var phase := 0.0
	var local_rng := RandomNumberGenerator.new()
	local_rng.seed = 13579

	for i in range(n):
		var norm := float(i) / float(n)
		var env := 1.0
		if float(i) < atk_samples:
			env = 0.5 - 0.5 * cos(PI * float(i) / atk_samples)
		var decay := exp(-3.8 * norm) * (1.0 - norm * norm)
		var f := lerpf(start_freq, end_freq, norm)
		phase += TAU * f / float(SAMPLE_RATE)
		lp = lerpf(lp, local_rng.randf_range(-1.0, 1.0), 0.12)
		var body := sin(phase) * 0.28 + lp * noise_amp
		var val := clampf(body * env * decay, -0.88, 0.88)
		bytes.encode_s16(i * 2, int(round(val * 32767.0)))

	return _build_wav(bytes)


func _build_wav(pcm_bytes: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm_bytes
	return wav
