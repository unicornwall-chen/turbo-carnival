extends Node

var bgm_player: AudioStreamPlayer
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_idx := 0
var muted := false
var current_bgm := ""
var streams := {}
var engine_player: AudioStreamPlayer
var drift_player: AudioStreamPlayer

func _ready() -> void:
	bgm_player = AudioStreamPlayer.new()
	bgm_player.volume_db = -10.0
	add_child(bgm_player)
	bgm_player.finished.connect(_on_bgm_finished)
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -4.0
		add_child(p)
		sfx_players.append(p)
	for k in ["bgm_menu", "bgm_race", "bgm_race2", "sfx_engine", "sfx_drift", "sfx_count", "sfx_go", "sfx_boost", "sfx_item_get", "sfx_item_use", "sfx_hit", "sfx_lap", "sfx_finish", "sfx_click"]:
		var path: String = "res://assets/audio/" + str(k) + (".ogg" if str(k).begins_with("bgm") else ".wav")
		if ResourceLoader.exists(path):
			streams[k] = load(path)
			if streams[k] is AudioStreamOggVorbis:
				streams[k].loop = true
	engine_player = _loop_player("sfx_engine")
	drift_player = _loop_player("sfx_drift")

func _loop_player(key: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	if streams.has(key):
		var w: AudioStreamWAV = streams[key]
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
		p.stream = w
	p.volume_db = -60.0
	add_child(p)
	return p

# 引擎聲隨車速升高、甩尾有胎聲；speed01 為 0～1.3
func drive_sound(speed01: float, gas: bool, drifting: bool) -> void:
	if muted:
		stop_drive_sound()
		return
	if not engine_player.playing:
		engine_player.play()
		drift_player.play()
	engine_player.pitch_scale = lerp(engine_player.pitch_scale, 0.62 + speed01 * 1.15 + (0.08 if gas else 0.0), 0.18)
	engine_player.volume_db = lerp(engine_player.volume_db, -21.0 if gas else -26.0, 0.12)
	drift_player.volume_db = lerp(drift_player.volume_db, -19.0 if drifting else -60.0, 0.3)

func stop_drive_sound() -> void:
	engine_player.stop()
	drift_player.stop()

func _on_bgm_finished() -> void:
	if not muted and current_bgm != "" and streams.has(current_bgm):
		bgm_player.play()

func play_bgm(name: String) -> void:
	if current_bgm == name and bgm_player.playing:
		return
	current_bgm = name
	bgm_player.pitch_scale = 1.0
	if not streams.has(name):
		return
	bgm_player.stream = streams[name]
	if not muted:
		bgm_player.play()

func stop_bgm() -> void:
	current_bgm = ""
	bgm_player.stop()

func play_sfx(name: String, pitch := 1.0) -> void:
	if muted or not streams.has(name):
		return
	var p: AudioStreamPlayer = sfx_players[sfx_idx]
	sfx_idx = (sfx_idx + 1) % sfx_players.size()
	p.stream = streams[name]
	p.pitch_scale = pitch
	p.play()

func toggle_mute() -> bool:
	muted = not muted
	if muted:
		bgm_player.stop()
	elif current_bgm != "" and streams.has(current_bgm):
		bgm_player.play()
	return muted
