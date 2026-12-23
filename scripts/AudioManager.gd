extends Node

var bgm_player: AudioStreamPlayer
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_idx := 0
var muted := false
var current_bgm := ""
var streams := {}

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
	for k in ["bgm_menu", "bgm_race", "sfx_count", "sfx_go", "sfx_boost", "sfx_item_get", "sfx_item_use", "sfx_hit", "sfx_lap", "sfx_finish", "sfx_click"]:
		var path: String = "res://assets/audio/" + str(k) + ".wav"
		if ResourceLoader.exists(path):
			streams[k] = load(path)

func _on_bgm_finished() -> void:
	if not muted and current_bgm != "" and streams.has(current_bgm):
		bgm_player.play()

func play_bgm(name: String) -> void:
	if current_bgm == name and bgm_player.playing:
		return
	current_bgm = name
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
