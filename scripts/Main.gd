extends Node

const MenuUIScript := preload("res://scripts/MenuUI.gd")
const WalldySplash := preload("res://scripts/brand/walldy_splash.gd")
const RaceSceneScript := preload("res://scripts/RaceScene.gd")

var current_node: Node = null
var cli_shot := ""
var cli_frames := -1
var frame_ctr := 0

func _ready() -> void:
	set_process(false)
	var args := OS.get_cmdline_user_args()
	var start_screen := "title"
	var start_race := false
	for a in args:
		if a.begins_with("--screen="):
			start_screen = a.substr(9)
		elif a.begins_with("--track="):
			GameData.selected_track = a.substr(8)
			start_race = true
		elif a.begins_with("--racer="):
			GameData.selected_racer = a.substr(8)
		elif a.begins_with("--shot="):
			cli_shot = a.substr(7)
		elif a.begins_with("--frames="):
			cli_frames = int(a.substr(9))

	if start_race:
		_launch_race(true)
	elif start_screen == "title" and cli_shot == "" and NetworkManager.pending_code == "":
		_play_splash()
	else:
		# 掃好友 QR 進來的不播，直接選車手加入
		_launch_menu(start_screen)

# WALLDY STUDIO 廠商畫面（粉彩夢幻版）：每次開遊戲播一次，點一下可跳過
func _play_splash() -> void:
	var cl := CanvasLayer.new()
	add_child(cl)
	current_node = cl
	var sp := WalldySplash.new()
	sp.style = "dream"
	cl.add_child(sp)
	sp.finished.connect(func(): _launch_menu("title"))

func _clear_current() -> void:
	if is_instance_valid(current_node):
		current_node.queue_free()
		current_node = null

func _launch_menu(screen := "title") -> void:
	_clear_current()
	var cl := CanvasLayer.new()
	add_child(cl)
	var menu := MenuUIScript.new()
	cl.add_child(menu)
	current_node = cl
	menu.start_race_requested.connect(func(): _launch_race(false))
	if screen == "online":
		GameData.mode = "online"
		NetworkManager.host_room(GameData.selected_racer)
	elif screen == "results" and cli_shot != "":
		# 僅供命令列截圖預覽；正式遊戲不可覆寫模式與場次
		GameData.mode = "gp"
		GameData.gp_race_index = 1
	if screen == "title" and NetworkManager.pending_code != "":
		# 好友用手機相機掃 QR 進來：選好車手就直接加入
		GameData.mode = "online"
		screen = "racer"
	menu.show_screen(screen)
	if cli_shot != "":
		set_process(true)

func _launch_race(demo_mode := false) -> void:
	set_process(false)
	_clear_current()
	var race := RaceSceneScript.new()
	if demo_mode:
		race.autopilot = true
		race.countdown = 0.0
		race.started = true
		if cli_shot != "":
			race.demo_shot_path = cli_shot
			race.demo_shot_frame = cli_frames if cli_frames > 0 else 110
			race.force_drift = false
			race.force_drift_dir = -1.0
	add_child(race)
	current_node = race
	race.race_finished.connect(func(results: Array):
		GameData.record_race_results(results)
		_launch_menu("results")
	)
	race.exit_requested.connect(func():
		NetworkManager.leave_room()
		_launch_menu("title")
	)

func _process(_dt: float) -> void:
	if cli_shot != "":
		frame_ctr += 1
		if frame_ctr == 8:
			var img := get_viewport().get_texture().get_image()
			img.save_png(cli_shot)
			print("SAVED_UI_SHOT:", cli_shot)
			get_tree().quit()
