extends Control

signal start_race_requested()

var font_bold: Font
var font_med: Font
var bg_tex: Texture2D
var trophy_tex: Texture2D
var portraits := {}

var current_screen := "title"
var root_layer: Control
var header_lbl: Label
var sub_lbl: Label
var content_box: Control
var btn_mute: Button

# Online UI refs
var online_code_title: Label
var online_code_lbl: Label
var online_trk_opt: OptionButton
var online_cc_opt: OptionButton
var online_qr_code := ""
var online_qr_rect: TextureRect
var online_status_lbl: Label
var online_roster_box: VBoxContainer
var online_join_input: LineEdit
var online_start_btn: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	size = get_viewport_rect().size
	get_viewport().size_changed.connect(func(): size = get_viewport_rect().size)
	font_bold = load("res://assets/fonts/GenSenRounded2TW-B.otf")
	font_med = load("res://assets/fonts/GenSenRounded2TW-M.otf")
	bg_tex = load("res://assets/ui/title_bg.png")
	trophy_tex = load("res://assets/ui/trophy.png")
	for r in GameData.RACERS:
		portraits[r["id"]] = load("res://assets/ui/portrait_" + r["id"] + ".png")

	# Full-screen clay carnival backdrop
	var bg := TextureRect.new()
	bg.texture = bg_tex
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(bg)

	# Subtle warm scrim for UI readability
	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.12, 0.08, 0.16, 0.18)
	add_child(scrim)

	root_layer = Control.new()
	root_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root_layer)

	# Mute button top-right
	btn_mute = mk_btn("音效：開", Color(0.24, 0.22, 0.34, 0.82), Color.WHITE, 16)
	btn_mute.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn_mute.offset_left = -132; btn_mute.offset_right = -18
	btn_mute.offset_top = 16; btn_mute.offset_bottom = 54
	btn_mute.pressed.connect(func():
		var m := AudioManager.toggle_mute()
		btn_mute.text = "音效：關" if m else "音效：開"
	)
	add_child(btn_mute)

	NetworkManager.room_updated.connect(_refresh_online_ui)
	NetworkManager.race_start_received.connect(func(payload: Dictionary):
		GameData.selected_track = str(payload.get("track", "candy_town"))
		GameData.selected_difficulty = str(payload.get("difficulty", "100cc"))
		GameData.mode = "online"
		start_race_requested.emit()
	)

	AudioManager.play_bgm("bgm_menu")
	show_screen("title")

func mk_style(bg: Color, border := Color(1, 1, 1, 0.9), radius := 20, bw := 3, shadow := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	if shadow > 0:
		s.shadow_color = Color(0.14, 0.08, 0.16, 0.28)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, 4)
	s.content_margin_left = 14; s.content_margin_right = 14
	s.content_margin_top = 10; s.content_margin_bottom = 10
	return s

func mk_btn(text: String, bg: Color, fg := Color.WHITE, fsize := 22, radius := 18) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", fsize)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_stylebox_override("normal", mk_style(bg, Color(1, 1, 1, 0.92), radius, 3, 5))
	b.add_theme_stylebox_override("hover", mk_style(bg.lightened(0.08), Color.WHITE, radius, 3, 6))
	b.add_theme_stylebox_override("pressed", mk_style(bg.darkened(0.10), Color.WHITE, radius, 3, 2))
	b.pressed.connect(func(): AudioManager.play_sfx("sfx_click"))
	return b

func mk_lbl(text: String, size: int, col := Color(0.24, 0.16, 0.22), bold := true, outline := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font_bold if bold else font_med)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if outline:
		l.add_theme_color_override("font_outline_color", Color(0.24, 0.12, 0.20, 0.92))
		l.add_theme_constant_override("outline_size", max(4, size / 7))
	return l

func clear_root() -> void:
	for c in root_layer.get_children():
		c.queue_free()

func show_screen(screen: String) -> void:
	current_screen = screen
	clear_root()
	match screen:
		"title": _build_title()
		"mode": _build_mode()
		"racer": _build_racer()
		"cup": _build_cup()
		"online": _build_online()
		"results": _build_results()

# ---------------------------------------------------------------- 1. TITLE
func _build_title() -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 18)
	root_layer.add_child(vbox)

	# Title badge
	var badge_wrap := CenterContainer.new()
	vbox.add_child(badge_wrap)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", mk_style(Color(0.99, 0.96, 0.90, 0.94), Color(0.98, 0.50, 0.34), 32, 6, 12))
	badge_wrap.add_child(badge)

	var bv := VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 4)
	badge.add_child(bv)

	var title := mk_lbl("渦輪嘉年華", 72, Color(0.94, 0.32, 0.38), true, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(title)

	var sub := mk_lbl("TURBO CARNIVAL · 原創 3D 微縮黏土卡丁車競速", 22, Color(0.36, 0.24, 0.32), true)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(sub)

	# Showcase row of all 8 clay racers
	var rrow := HBoxContainer.new()
	rrow.alignment = BoxContainer.ALIGNMENT_CENTER
	rrow.add_theme_constant_override("separation", 10)
	vbox.add_child(rrow)
	for r in GameData.RACERS:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(108, 118)
		card.add_theme_stylebox_override("panel", mk_style(Color(1.0, 0.98, 0.94, 0.92), r["color"], 18, 3, 4))
		rrow.add_child(card)
		var cv := VBoxContainer.new(); cv.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(cv)
		var tr := TextureRect.new()
		tr.texture = portraits[r["id"]]
		tr.custom_minimum_size = Vector2(78, 78)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cv.add_child(tr)
		var nl := mk_lbl(r["name"], 13, Color(0.26, 0.18, 0.24), true)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(nl)

	# Start CTA
	var cta_wrap := CenterContainer.new()
	vbox.add_child(cta_wrap)
	var btn_go := mk_btn("  開始遊戲  ", Color(0.95, 0.38, 0.26), Color.WHITE, 34, 28)
	btn_go.custom_minimum_size = Vector2(310, 74)
	btn_go.pressed.connect(func(): show_screen("mode"))
	cta_wrap.add_child(btn_go)

	var foot := mk_lbl("8 位原創車手 · 8 條黏土賽道 · 支援手機單機與 4 人 QR 連線對戰", 18, Color.WHITE, true, true)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(foot)

# ---------------------------------------------------------------- HEADER HELPER
func _build_shell(title_txt: String, sub_txt: String, back_target: String) -> VBoxContainer:
	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 36)
	outer.add_theme_constant_override("margin_right", 36)
	outer.add_theme_constant_override("margin_top", 20)
	outer.add_theme_constant_override("margin_bottom", 22)
	root_layer.add_child(outer)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	outer.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	vbox.add_child(top)

	if back_target != "":
		var b_back := mk_btn("← 返回", Color(0.32, 0.30, 0.42, 0.90), Color.WHITE, 20, 16)
		b_back.custom_minimum_size = Vector2(116, 48)
		b_back.pressed.connect(func():
			NetworkManager.leave_room()
			NetworkManager.pending_code = ""
			show_screen(back_target)
		)
		top.add_child(b_back)

	var tb := VBoxContainer.new()
	top.add_child(tb)
	var h := mk_lbl(title_txt, 38, Color.WHITE, true, true)
	tb.add_child(h)
	if sub_txt != "":
		var s := mk_lbl(sub_txt, 17, Color(1.0, 0.96, 0.88), false, true)
		tb.add_child(s)

	return vbox

# ---------------------------------------------------------------- 2. MODE SELECT
func _build_mode() -> void:
	var vbox := _build_shell("選擇遊戲模式", "單人暢玩大獎賽與計時賽，或開房與好友手機連線對戰！", "title")

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	vbox.add_child(row)

	var modes := [
		["gp", "單人大獎賽", "挑戰 2 大盃賽（各 4 條賽道）
與 7 位 AI 車手爭奪總積分冠軍！", Color(0.95, 0.42, 0.48), "獎盃積分 · 8人競速"],
		["time_trial", "計時賽", "獨自奔馳任選賽道，附贈 3 次渦輪衝刺
挑戰個人最快單場紀錄！", Color(0.24, 0.66, 0.94), "單人極速 · 最佳紀錄"],
		["online", "連線對戰", "最多 4 位真人手機連線（房號＋QR 掃碼）
其餘名額自動由 AI 補滿 8 位！", Color(0.32, 0.78, 0.46), "房號＋QR · 4人連線"],
	]
	for md in modes:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(360, 410)
		card.add_theme_stylebox_override("panel", mk_style(Color(0.99, 0.97, 0.93, 0.96), md[3], 28, 5, 10))
		row.add_child(card)

		var cv := VBoxContainer.new()
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.add_theme_constant_override("separation", 18)
		card.add_child(cv)

		var tag_p := PanelContainer.new()
		tag_p.add_theme_stylebox_override("panel", mk_style(md[3], Color.WHITE, 14, 2, 0))
		var tl := mk_lbl(md[4], 16, Color.WHITE, true)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag_p.add_child(tl)
		cv.add_child(tag_p)

		var mt := mk_lbl(md[1], 36, Color(0.24, 0.16, 0.22), true)
		mt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(mt)

		var desc := mk_lbl(md[2], 18, Color(0.36, 0.28, 0.34), false)
		desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD
		cv.add_child(desc)

		var btn := mk_btn("選擇此模式", md[3], Color.WHITE, 24, 20)
		btn.custom_minimum_size = Vector2(220, 58)
		var mode_id: String = md[0]
		btn.pressed.connect(func():
			NetworkManager.leave_room()
			GameData.mode = mode_id
			show_screen("racer")
		)
		var bw := CenterContainer.new(); bw.add_child(btn)
		cv.add_child(bw)

# ---------------------------------------------------------------- 3. RACER SELECT
func _build_racer() -> void:
	var vbox := _build_shell("選擇你的車手", "每位原創車手都有獨特的速度、加速與過彎手感", "mode")

	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 14)
	vbox.add_child(grid)

	for r in GameData.RACERS:
		var sel: bool = (r["id"] == GameData.selected_racer)
		var bg := Color(1.0, 0.96, 0.84, 0.98) if sel else Color(0.99, 0.98, 0.96, 0.94)
		var bd: Color = Color(0.98, 0.42, 0.22) if sel else r["color"]
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", mk_style(bg, bd, 22, 5 if sel else 3, 6))
		grid.add_child(card)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		card.add_child(hb)

		var tr := TextureRect.new()
		tr.texture = portraits[r["id"]]
		tr.custom_minimum_size = Vector2(106, 106)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hb.add_child(tr)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.alignment = BoxContainer.ALIGNMENT_CENTER
		info.add_theme_constant_override("separation", 4)
		hb.add_child(info)

		var nm := mk_lbl(r["name"] + (" ★" if sel else ""), 22, Color(0.22, 0.14, 0.20), true)
		info.add_child(nm)
		for st_pair in [["速度", r["speed"], Color(0.95, 0.42, 0.30)], ["加速", r["accel"], Color(0.24, 0.72, 0.94)], ["過彎", r["handling"], Color(0.36, 0.80, 0.42)]]:
			var sr := HBoxContainer.new()
			sr.add_theme_constant_override("separation", 6)
			info.add_child(sr)
			var sl := mk_lbl(st_pair[0], 14, Color(0.36, 0.28, 0.34), false)
			sl.custom_minimum_size = Vector2(36, 18)
			sr.add_child(sl)
			var bar := ProgressBar.new()
			bar.min_value = 0; bar.max_value = 5; bar.value = st_pair[1]
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(88, 14)
			bar.add_theme_stylebox_override("fill", mk_style(st_pair[2], st_pair[2], 6, 0, 0))
			bar.add_theme_stylebox_override("background", mk_style(Color(0.86, 0.83, 0.80), Color.TRANSPARENT, 6, 0, 0))
			sr.add_child(bar)

		var rid: String = r["id"]
		var click_btn := Button.new()
		click_btn.flat = true
		click_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		click_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		click_btn.pressed.connect(func():
			AudioManager.play_sfx("sfx_click")
			GameData.selected_racer = rid
			show_screen("racer")
		)
		card.add_child(click_btn)

	# Bottom bar
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(foot)
	var next_txt := "選擇盃賽與賽道 →"
	if GameData.mode == "online":
		next_txt = "加入房間 %s →" % NetworkManager.pending_code if NetworkManager.pending_code != "" else "前往連線房間 →"
	var btn_next := mk_btn(next_txt, Color(0.95, 0.38, 0.26), Color.WHITE, 26, 22)
	btn_next.custom_minimum_size = Vector2(280, 60)
	btn_next.pressed.connect(func():
		if GameData.mode == "online":
			if NetworkManager.pending_code != "":
				var code := NetworkManager.pending_code
				NetworkManager.pending_code = ""
				NetworkManager.join_room(code, GameData.selected_racer)
			else:
				NetworkManager.host_room(GameData.selected_racer)
			show_screen("online")
		else:
			show_screen("cup")
	)
	foot.add_child(btn_next)

# ---------------------------------------------------------------- 4. CUP / TRACK & DIFFICULTY
func _build_cup() -> void:
	var sub := "選擇盃賽與難度（連續挑戰 4 條賽道）" if GameData.mode == "gp" else "任選 8 條原創賽道與難度挑戰極速紀錄"
	var vbox := _build_shell("選擇盃賽、賽道與難度", sub, "racer")

	# Top bar: Cup Tabs + Difficulty Pills
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 14)
	vbox.add_child(top_bar)

	for c in GameData.CUPS:
		var is_sel: bool = (c["id"] == GameData.selected_cup)
		var cid: String = c["id"]
		var cb := mk_btn(c["name"], c["color"] if is_sel else Color(0.96, 0.94, 0.92, 0.92), Color.WHITE if is_sel else Color(0.26, 0.18, 0.24), 22, 18)
		cb.custom_minimum_size = Vector2(210, 50)
		cb.pressed.connect(func():
			GameData.selected_cup = cid
			GameData.selected_track = GameData.get_cup(cid)["tracks"][0]
			show_screen("cup")
		)
		top_bar.add_child(cb)

	var spacer := Control.new(); spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(spacer)

	var dlbl := mk_lbl("難度：", 20, Color.WHITE, true, true)
	top_bar.add_child(dlbl)
	for dk in ["50cc", "100cc", "150cc"]:
		var is_d: bool = (dk == GameData.selected_difficulty)
		var dcol := Color(0.96, 0.56, 0.18) if is_d else Color(0.96, 0.94, 0.92, 0.90)
		var db := mk_btn(GameData.DIFFICULTIES[dk]["label"], dcol, Color.WHITE if is_d else Color(0.26, 0.18, 0.24), 18, 16)
		db.custom_minimum_size = Vector2(138, 46)
		var dkey: String = dk
		db.pressed.connect(func():
			GameData.selected_difficulty = dkey
			show_screen("cup")
		)
		top_bar.add_child(db)

	# 4 Tracks of selected Cup
	var cup := GameData.get_cup(GameData.selected_cup)
	var trow := GridContainer.new()
	trow.columns = 2
	trow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	trow.add_theme_constant_override("h_separation", 18)
	trow.add_theme_constant_override("v_separation", 16)
	vbox.add_child(trow)

	var tracks: Array = cup["tracks"]
	for i in tracks.size():
		var tid: String = tracks[i]
		var trk := GameData.get_track(tid)
		var sel := (tid == GameData.selected_track) or (GameData.mode == "gp" and i == 0)
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var bg := Color(1.0, 0.97, 0.88, 0.98) if sel else Color(0.99, 0.98, 0.95, 0.94)
		card.add_theme_stylebox_override("panel", mk_style(bg, trk["accent"], 22, 5 if sel else 3, 6))
		trow.add_child(card)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 14)
		card.add_child(hb)

		# Track panorama thumbnail preview
		var thumb := TextureRect.new()
		thumb.texture = load(trk["pano_tex"])
		thumb.custom_minimum_size = Vector2(196, 130)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		hb.add_child(thumb)

		var iv := VBoxContainer.new()
		iv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		iv.alignment = BoxContainer.ALIGNMENT_CENTER
		iv.add_theme_constant_override("separation", 6)
		hb.add_child(iv)

		var badge := mk_lbl("第 %d 戰 · %s" % [i + 1, cup["name"]], 15, trk["accent"].darkened(0.15), true)
		iv.add_child(badge)
		var tn := mk_lbl(trk["name"], 30, Color(0.22, 0.14, 0.20), true)
		iv.add_child(tn)
		var ts := mk_lbl(trk["subtitle"], 16, Color(0.38, 0.30, 0.36), false)
		ts.autowrap_mode = TextServer.AUTOWRAP_WORD
		iv.add_child(ts)
		if GameData.best_times.has(tid):
			var bt := mk_lbl("最佳紀錄：" + GameData.fmt_time(float(GameData.best_times[tid])), 15, Color(0.16, 0.56, 0.34), true)
			iv.add_child(bt)

		var tkey: String = tid
		var cbtn := Button.new()
		cbtn.flat = true
		cbtn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cbtn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cbtn.pressed.connect(func():
			AudioManager.play_sfx("sfx_click")
			GameData.selected_track = tkey
			show_screen("cup")
		)
		card.add_child(cbtn)

	# Start CTA
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(foot)
	var go_lbl := "開始 %s！" % cup["name"] if GameData.mode == "gp" else "出發！%s" % GameData.get_track(GameData.selected_track)["name"]
	var btn_start := mk_btn(go_lbl, Color(0.95, 0.36, 0.26), Color.WHITE, 28, 22)
	btn_start.custom_minimum_size = Vector2(310, 62)
	btn_start.pressed.connect(func():
		if GameData.mode == "gp":
			GameData.start_new_gp()
		start_race_requested.emit()
	)
	foot.add_child(btn_start)

# ---------------------------------------------------------------- 5. ONLINE LOBBY
func _build_online() -> void:
	var vbox := _build_shell("連線對戰房間", "最多 4 位真人手機連線（每支手機獨立畫面），其餘車位自動由 AI 補滿 8 位", "racer")

	var main_row := HBoxContainer.new()
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_row.add_theme_constant_override("separation", 22)
	vbox.add_child(main_row)

	# Left card: Room Code + Real QR Code + Join Input
	var left_card := PanelContainer.new()
	left_card.custom_minimum_size = Vector2(460, 0)
	left_card.add_theme_stylebox_override("panel", mk_style(Color(0.99, 0.97, 0.94, 0.96), Color(0.32, 0.76, 0.50), 24, 4, 8))
	main_row.add_child(left_card)

	var lv := VBoxContainer.new()
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	lv.add_theme_constant_override("separation", 12)
	left_card.add_child(lv)

	online_code_title = mk_lbl("你的房號（分享給好友加入）", 18, Color(0.36, 0.28, 0.34), true)
	online_code_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_child(online_code_title)

	online_code_lbl = mk_lbl(NetworkManager.room_code, 44, Color(0.92, 0.32, 0.34), true)
	online_code_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_child(online_code_lbl)

	var qr_wrap := CenterContainer.new()
	lv.add_child(qr_wrap)
	var qr_frame := PanelContainer.new()
	qr_frame.add_theme_stylebox_override("panel", mk_style(Color.WHITE, Color(0.24, 0.20, 0.30), 16, 3, 4))
	qr_wrap.add_child(qr_frame)
	online_qr_code = ""
	online_qr_rect = TextureRect.new()
	online_qr_rect.custom_minimum_size = Vector2(188, 188)
	online_qr_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	online_qr_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	qr_frame.add_child(online_qr_rect)

	var sep := HSeparator.new()
	lv.add_child(sep)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	lv.add_child(join_row)
	online_join_input = LineEdit.new()
	online_join_input.placeholder_text = "輸入好友房號 (例如 TC4829)"
	online_join_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	online_join_input.add_theme_font_override("font", font_bold)
	online_join_input.add_theme_font_size_override("font_size", 18)
	join_row.add_child(online_join_input)
	online_join_input.text_submitted.connect(func(t: String): NetworkManager.join_room(t, GameData.selected_racer))
	if NetworkManager.is_touch_web():
		# 手機瀏覽器點遊戲內輸入框不會跳出鍵盤，改開網頁輸入框
		online_join_input.editable = false
		online_join_input.placeholder_text = "點這裡輸入好友房號"
		online_join_input.gui_input.connect(func(e: InputEvent):
			if e is InputEventMouseButton and e.pressed:
				NetworkManager.ask_code()
		)

	var btn_join := mk_btn("加入", Color(0.24, 0.62, 0.94), Color.WHITE, 18, 14)
	btn_join.custom_minimum_size = Vector2(88, 44)
	btn_join.pressed.connect(func():
		if NetworkManager.is_touch_web():
			NetworkManager.ask_code()
		else:
			NetworkManager.join_room(online_join_input.text, GameData.selected_racer)
	)
	join_row.add_child(btn_join)

	var btn_scan := mk_btn("開啟相機掃描 QR Code 加入", Color(0.32, 0.74, 0.44), Color.WHITE, 18, 16)
	btn_scan.custom_minimum_size = Vector2(0, 46)
	btn_scan.pressed.connect(func(): NetworkManager.start_qr_scan())
	lv.add_child(btn_scan)

	# Right card: 8-Slot Roster + Track/CC Picker + Start Button
	var right_card := PanelContainer.new()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.add_theme_stylebox_override("panel", mk_style(Color(0.99, 0.97, 0.94, 0.96), Color(0.28, 0.62, 0.94), 24, 4, 8))
	main_row.add_child(right_card)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 12)
	right_card.add_child(rv)

	var rt_row := HBoxContainer.new()
	rv.add_child(rt_row)
	var rtitle := mk_lbl("參賽車手名單（最多 4 真人＋AI 補滿）", 20, Color(0.24, 0.16, 0.22), true)
	rtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt_row.add_child(rtitle)
	var btn_racer := mk_btn("換車手", Color(0.60, 0.44, 0.86), Color.WHITE, 16, 14)
	btn_racer.pressed.connect(func(): NetworkManager.change_racer())
	rt_row.add_child(btn_racer)

	online_roster_box = VBoxContainer.new()
	online_roster_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	online_roster_box.add_theme_constant_override("separation", 6)
	rv.add_child(online_roster_box)

	# Track & Difficulty quick selector for Host
	var opt_row := HBoxContainer.new()
	opt_row.add_theme_constant_override("separation", 10)
	rv.add_child(opt_row)
	opt_row.add_child(mk_lbl("賽道：", 18, Color(0.26, 0.18, 0.24), true))
	var trk_opt := OptionButton.new()
	trk_opt.add_theme_font_override("font", font_bold)
	trk_opt.add_theme_font_size_override("font_size", 18)
	var tid_list := GameData.TRACKS.keys()
	for i in tid_list.size():
		var tid: String = tid_list[i]
		trk_opt.add_item(GameData.TRACKS[tid]["name"], i)
		if tid == GameData.selected_track:
			trk_opt.selected = i
	trk_opt.item_selected.connect(func(idx: int): NetworkManager.set_room_options(tid_list[idx], NetworkManager.room_difficulty))
	online_trk_opt = trk_opt
	opt_row.add_child(trk_opt)

	opt_row.add_child(mk_lbl("難度：", 18, Color(0.26, 0.18, 0.24), true))
	var cc_opt := OptionButton.new()
	cc_opt.add_theme_font_override("font", font_bold)
	cc_opt.add_theme_font_size_override("font_size", 18)
	var ccs := ["50cc", "100cc", "150cc"]
	for i in ccs.size():
		cc_opt.add_item(ccs[i], i)
		if ccs[i] == GameData.selected_difficulty:
			cc_opt.selected = i
	cc_opt.item_selected.connect(func(idx: int): NetworkManager.set_room_options(NetworkManager.room_track, ccs[idx]))
	online_cc_opt = cc_opt
	opt_row.add_child(cc_opt)

	online_status_lbl = mk_lbl(NetworkManager.status_text, 16, Color(0.22, 0.50, 0.34), true)
	rv.add_child(online_status_lbl)

	online_start_btn = mk_btn("房主開始連線比賽！", Color(0.95, 0.36, 0.26), Color.WHITE, 24, 18)
	online_start_btn.custom_minimum_size = Vector2(0, 56)
	online_start_btn.pressed.connect(func():
		NetworkManager.host_start_race()
	)
	rv.add_child(online_start_btn)

	_refresh_online_ui()

func _refresh_online_ui() -> void:
	if current_screen != "online" or not is_instance_valid(online_roster_box):
		return
	var host := NetworkManager.is_host
	online_code_title.text = "你的房號（分享給好友加入）" if host else "已加入好友的房間"
	online_code_lbl.text = NetworkManager.room_code
	if online_qr_code != NetworkManager.room_code and NetworkManager.room_code != "":
		online_qr_code = NetworkManager.room_code
		online_qr_rect.texture = QRGenerator.generate_texture(NetworkManager.qr_text(), 6)
	online_status_lbl.text = NetworkManager.status_text
	online_start_btn.disabled = not (host and NetworkManager.connected)
	online_start_btn.text = "開始連線比賽！" if host else "等待房主開始…"
	online_trk_opt.disabled = not host
	online_cc_opt.disabled = not host
	online_trk_opt.selected = GameData.TRACKS.keys().find(NetworkManager.room_track)
	online_cc_opt.selected = ["50cc", "100cc", "150cc"].find(NetworkManager.room_difficulty)

	for c in online_roster_box.get_children():
		c.queue_free()

	var used_racers := []
	for s in NetworkManager.human_players:
		used_racers.append(NetworkManager.human_players[s]["racer"])
	var ai_pool := []
	for r in GameData.RACERS:
		if not used_racers.has(r["id"]):
			ai_pool.append(r)

	var ai_i := 0
	for slot in 8:
		var row := PanelContainer.new()
		var is_h := NetworkManager.human_players.has(slot)
		row.add_theme_stylebox_override("panel", mk_style(Color(0.92, 0.98, 0.93) if is_h else Color(0.96, 0.95, 0.93), Color(0.32, 0.78, 0.46) if is_h else Color(0.84, 0.80, 0.76), 12, 2, 0))
		online_roster_box.add_child(row)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		row.add_child(hb)
		var rinfo: Dictionary = GameData.get_racer(NetworkManager.human_players[slot]["racer"]) if is_h else ai_pool[ai_i % ai_pool.size()]
		if not is_h: ai_i += 1
		var badge := mk_lbl("真人 %d" % (slot + 1) if is_h else "AI 補位", 15, Color(0.16, 0.54, 0.30) if is_h else Color(0.46, 0.42, 0.48), true)
		badge.custom_minimum_size = Vector2(72, 24)
		hb.add_child(badge)
		var nm := mk_lbl((NetworkManager.human_players[slot]["name"] + ("（你）" if slot == NetworkManager.local_slot else "") + ("（房主）" if slot == 0 else "") + " · " if is_h else "") + rinfo["name"], 17, Color(0.22, 0.16, 0.22), true)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(nm)
		var rdy := mk_lbl("準備完成" if is_h else "自動出戰", 14, Color(0.32, 0.58, 0.42) if is_h else Color(0.55, 0.52, 0.56), false)
		hb.add_child(rdy)

# ---------------------------------------------------------------- 6. RESULTS & CUP TALLY
func _build_results() -> void:
	var trk := GameData.get_track(GameData.selected_track)
	var cup := GameData.get_cup(GameData.selected_cup)
	var sub := "%s · 第 %d / 4 場結算" % [cup["name"], GameData.gp_race_index + 1] if GameData.mode == "gp" else "%s · %s 比賽結算" % [trk["name"], GameData.selected_difficulty]
	var vbox := _build_shell("比賽結算與積分榜", sub, "")

	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", mk_style(Color(0.99, 0.97, 0.93, 0.97), Color(0.98, 0.72, 0.20), 26, 5, 10))
	vbox.add_child(panel)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 24)
	panel.add_child(hb)

	# Left trophy highlight
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(270, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 12)
	hb.add_child(left)

	var tr_img := TextureRect.new()
	tr_img.texture = trophy_tex
	tr_img.custom_minimum_size = Vector2(168, 168)
	tr_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	left.add_child(tr_img)

	var rows: Array = GameData.last_race_results.duplicate()
	if rows.is_empty():
		for i in GameData.RACERS.size():
			var rc: Dictionary = GameData.RACERS[i]
			rows.append({
				"rank": i + 1, "id": rc["id"], "name": rc["name"],
				"time": 82.45 + i * 1.65, "is_player": i == 0,
				"points": GameData.CUP_POINTS[i], "total_points": GameData.CUP_POINTS[i] * 2
			})
	var p_rank := 1
	var p_time := 82.45
	for row in rows:
		if row["is_player"]:
			p_rank = int(row["rank"])
			p_time = float(row["time"])
			break
	var hl := mk_lbl("第 %d 名！" % p_rank, 44, Color(0.94, 0.34, 0.30), true)
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(hl)
	var ht := mk_lbl("完賽時間 " + GameData.fmt_time(p_time), 20, Color(0.32, 0.24, 0.30), true)
	ht.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(ht)

	# Right ranking table
	var table := VBoxContainer.new()
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.alignment = BoxContainer.ALIGNMENT_CENTER
	table.add_theme_constant_override("separation", 6)
	hb.add_child(table)

	# rows already prepared above

	for row in rows:
		var is_p: bool = bool(row["is_player"])
		var rpanel := PanelContainer.new()
		rpanel.add_theme_stylebox_override("panel", mk_style(Color(1.0, 0.94, 0.78) if is_p else Color(0.97, 0.96, 0.94), Color(0.95, 0.44, 0.22) if is_p else Color(0.86, 0.82, 0.78), 14, 3 if is_p else 1, 0))
		table.add_child(rpanel)
		var rh := HBoxContainer.new()
		rh.add_theme_constant_override("separation", 12)
		rpanel.add_child(rh)

		var rk := mk_lbl("第%d名" % int(row["rank"]), 20, Color(0.90, 0.32, 0.28) if int(row["rank"]) <= 3 else Color(0.36, 0.30, 0.36), true)
		rk.custom_minimum_size = Vector2(68, 28)
		rh.add_child(rk)

		var av := TextureRect.new()
		av.texture = portraits.get(row["id"], portraits["fox"])
		av.custom_minimum_size = Vector2(36, 36)
		av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rh.add_child(av)

		var nm := mk_lbl(str(row["name"]) + (" (你)" if is_p else ""), 20, Color(0.22, 0.14, 0.20), true)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rh.add_child(nm)

		var tm := mk_lbl(GameData.fmt_time(float(row["time"])), 18, Color(0.34, 0.28, 0.34), false)
		tm.custom_minimum_size = Vector2(105, 24)
		rh.add_child(tm)

		if GameData.mode != "time_trial":
			var pt := mk_lbl("+%d 分" % int(row["points"]), 18, Color(0.18, 0.58, 0.34), true)
			pt.custom_minimum_size = Vector2(72, 24)
			rh.add_child(pt)
		if GameData.mode == "gp":
			var tot := mk_lbl("總計 %d" % int(row["total_points"]), 18, Color(0.84, 0.44, 0.14), true)
			tot.custom_minimum_size = Vector2(88, 24)
			rh.add_child(tot)

	# Bottom actions
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_END
	brow.add_theme_constant_override("separation", 14)
	vbox.add_child(brow)

	var b_home := mk_btn("返回主選單", Color(0.36, 0.34, 0.46), Color.WHITE, 22, 18)
	b_home.custom_minimum_size = Vector2(180, 56)
	b_home.pressed.connect(func():
		NetworkManager.leave_room()
		show_screen("title")
	)
	brow.add_child(b_home)

	if GameData.mode == "online":
		var b_room := mk_btn("回到連線房間 →", Color(0.95, 0.36, 0.26), Color.WHITE, 24, 18)
		b_room.custom_minimum_size = Vector2(240, 56)
		b_room.pressed.connect(func():
			if not NetworkManager.is_online:
				NetworkManager.host_room(GameData.selected_racer)
			show_screen("online")
		)
		brow.add_child(b_room)
		return

	var b_again := mk_btn("再比一場", Color(0.24, 0.64, 0.94), Color.WHITE, 22, 18)
	b_again.custom_minimum_size = Vector2(170, 56)
	b_again.pressed.connect(func(): start_race_requested.emit())
	brow.add_child(b_again)

	if GameData.mode == "gp" and GameData.gp_race_index < 3:
		var b_next := mk_btn("下一場賽道 →", Color(0.95, 0.36, 0.26), Color.WHITE, 24, 18)
		b_next.custom_minimum_size = Vector2(220, 56)
		b_next.pressed.connect(func():
			GameData.advance_gp_race()
			start_race_requested.emit()
		)
		brow.add_child(b_next)
