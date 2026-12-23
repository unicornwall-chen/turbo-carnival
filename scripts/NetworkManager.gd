extends Node
# 連線架構（最多 4 位真人）：
#  - 每支手機只負責「自己的車」，房主另外負責所有 AI。
#  - 各自的車況送給房主，房主彙整 8 台車後廣播給大家。
#  - 使用道具會廣播，每支手機判定「自己負責的車」有沒有被打中。
#  - 房主統一決定何時結束比賽與最終名次。

signal room_updated()
signal race_start_received(payload: Dictionary)
signal go_received()
signal states_received(rows: Array, host_time: float, wait_left: float)
signal item_used(ev: Dictionary)
signal player_left(slot: int, pname: String, racer: String)
signal results_received(rows: Array)
signal host_lost()

const VERSION := 3
const MAX_HUMANS := 4
const LOAD_TIMEOUT := 20.0
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var is_online := false
var is_host := false
var connected := false       # 房主：房間已開；加入者：已在房內
var in_race := false
var room_code := ""
var status_text := "尚未連線"
var local_slot := 0
var human_players := {}      # slot(int 0..3) -> {name, racer, peer_id}
var room_track := "candy_town"
var room_difficulty := "100cc"
var race_id := 0
var race_order: Array = []   # 本場起跑順序（車手 id，前到後）
var pending_code := ""       # 從 QR 網址帶進來、等玩家選好車手再加入的房號

var _js: JavaScriptObject = null
var _note := ""              # 重新開房時要留在畫面上的原因（例如找不到房間）
var _loaded := {}
var _load_t := 0.0
var _go_msec := -1
var _seq := 0
var _last_seq := {}
var _peer_state := {}        # slot -> 該玩家最新車況（房主用）

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_web():
		return
	# 連線程式打包在遊戲內，匯出後不需要另外複製檔案
	for f in ["peerjs.min.js", "jsQR.js", "turbo_net.js"]:
		var src := FileAccess.get_file_as_string("res://web/" + f)
		if src == "":
			push_error("缺少連線程式 res://web/" + f)
		else:
			JavaScriptBridge.eval(src, true)
	_js = JavaScriptBridge.get_interface("TurboNet")
	if _js:
		pending_code = parse_code(str(_js.roomParam()))

func is_web() -> bool:
	return OS.has_feature("web")

func gen_room_code() -> String:
	var s := "TC"
	for _i in 4:
		s += CODE_CHARS[randi() % CODE_CHARS.length()]
	return s

# 接受「TC4829」、「TURBOCARNIVAL:TC4829」或「https://…?room=TC4829」
func parse_code(text: String) -> String:
	var t := text.strip_edges().to_upper()
	if t.contains("ROOM="):
		t = t.get_slice("ROOM=", 1).get_slice("&", 0)
	elif t.contains(":"):
		t = t.get_slice(":", t.get_slice_count(":") - 1)
	t = t.replace(" ", "")
	if t.length() != 6 or not t.begins_with("TC"):
		return ""
	for i in range(2, 6):
		if not CODE_CHARS.contains(t[i]):
			return ""
	return t

func qr_text() -> String:
	if _js:
		var u := str(_js.pageUrl())
		if u != "" and (u + "?room=" + room_code).length() <= QRGenerator.MAX_BYTES:
			return u + "?room=" + room_code
	return "TURBOCARNIVAL:" + room_code

# ------------------------------------------------------------ 房間
func host_room(racer_id: String, note := "") -> String:
	_reset_state()
	_note = note
	is_online = true
	is_host = true
	room_code = gen_room_code()
	room_track = GameData.selected_track
	room_difficulty = GameData.selected_difficulty
	human_players = {0: {"name": "玩家 1", "racer": racer_id, "peer_id": "host"}}
	if _js:
		status_text = note if note != "" else "正在開啟房間…"
		_js.hostRoom(room_code)
	else:
		status_text = "連線對戰請使用網頁版"
	room_updated.emit()
	return room_code

func join_room(text: String, racer_id: String) -> void:
	var code := parse_code(text)
	if code == "":
		status_text = "房號格式不對，應為 TC 開頭共 6 碼"
		room_updated.emit()
		return
	if is_host and code == room_code:
		status_text = "這是你自己的房號，請輸入好友的房號"
		room_updated.emit()
		return
	if not _js:
		status_text = "連線對戰請使用網頁版"
		room_updated.emit()
		return
	_reset_state()
	is_online = true
	room_code = code
	status_text = "正在連線至房間 " + code + "…"
	_js.joinRoom(code, racer_id, VERSION)
	room_updated.emit()

func start_qr_scan() -> void:
	if _js:
		_js.startQRScan()

func ask_code() -> void:
	if _js:
		_js.askCode()

func is_touch_web() -> bool:
	return _js != null and bool(_js.isTouch())

func leave_room() -> void:
	if not is_online:
		return
	_reset_state()
	status_text = "已離開房間"
	if _js:
		_js.leave()
	room_updated.emit()

func _reset_state() -> void:
	is_online = false
	is_host = false
	connected = false
	in_race = false
	room_code = ""
	local_slot = 0
	human_players = {}
	race_order = []
	_loaded.clear()
	_last_seq.clear()
	_peer_state.clear()
	_go_msec = -1

func slot_of_racer(racer: String) -> int:
	for s in human_players:
		if human_players[s]["racer"] == racer:
			return s
	return -1

func _slot_of_peer(pid: String) -> int:
	for s in human_players:
		if human_players[s]["peer_id"] == pid:
			return s
	return -1

# 每位車手只能有一人使用：想要的被選走時給下一位空的
func _free_racer(want: String, ignore_slot := -1) -> String:
	var ids := GameData.RACERS.map(func(r): return r["id"])
	var start: int = max(0, ids.find(want))
	for k in ids.size():
		var id: String = ids[(start + k) % ids.size()]
		var s := slot_of_racer(id)
		if s < 0 or s == ignore_slot:
			return id
	return want

func change_racer() -> void:
	if not is_online or in_race:
		return
	if is_host:
		_apply_racer_change(0)
	else:
		_send_host({"type": "racer"})

func _apply_racer_change(slot: int) -> void:
	var ids := GameData.RACERS.map(func(r): return r["id"])
	var cur: int = ids.find(human_players[slot]["racer"])
	human_players[slot]["racer"] = _free_racer(ids[(cur + 1) % ids.size()], slot)
	if slot == 0:
		GameData.selected_racer = human_players[0]["racer"]
	push_roster()

func set_room_options(track: String, difficulty: String) -> void:
	if is_host:
		room_track = track
		room_difficulty = difficulty
		push_roster()

func push_roster() -> void:
	if not is_host:
		return
	if connected:
		status_text = "目前真人玩家：%d / 4（其餘由 AI 補滿）" % human_players.size() if human_players.size() > 1 else _note if _note != "" else "等待好友掃碼或輸入房號加入（其餘由 AI 補滿）"
	for s in human_players:
		if s != 0:
			_send_peer(human_players[s]["peer_id"], {"type": "roster", "humans": human_players, "slot": s, "track": room_track, "diff": room_difficulty})
	room_updated.emit()

# ------------------------------------------------------------ 比賽
func host_start_race() -> void:
	if not is_host or in_race:
		return
	race_id += 1
	var humans := human_players.values().map(func(h): return h["racer"])
	humans.shuffle() # 真人起跑位置每場隨機，較公平
	race_order = []
	for r in GameData.RACERS:
		if not humans.has(r["id"]):
			race_order.append(r["id"])
	race_order.append_array(humans)
	_begin_race()
	var payload := {"type": "start_race", "track": room_track, "difficulty": room_difficulty, "humans": human_players, "order": race_order, "rid": race_id}
	_broadcast(payload)
	race_start_received.emit(payload)

func _begin_race() -> void:
	in_race = true
	_loaded.clear()
	_load_t = 0.0
	_go_msec = -1
	_last_seq.clear()
	_peer_state.clear()

func notify_loaded() -> void:
	if is_host:
		_loaded[0] = true
	else:
		_send_host({"type": "loaded", "rid": race_id})

# 收到「開始倒數」後經過的秒數；還沒開始回傳 -1
func go_elapsed() -> float:
	return -1.0 if _go_msec < 0 else float(Time.get_ticks_msec() - _go_msec) / 1000.0

func _check_go(dt: float) -> void:
	if not (is_host and in_race) or _go_msec >= 0 or not _loaded.has(0):
		return
	_load_t += dt
	for s in human_players:
		if not _loaded.has(s) and _load_t < LOAD_TIMEOUT:
			return
	_go_msec = Time.get_ticks_msec()
	_broadcast({"type": "go", "rid": race_id})
	go_received.emit()

func send_states(rows: Array, t: float, wait_left: float) -> void:
	_seq += 1
	var m := {"type": "st", "n": _seq, "rid": race_id, "r": rows}
	if is_host:
		m["t"] = t
		m["w"] = wait_left
	if _js:
		_js.fast(JSON.stringify(m))

func send_item(ev: Dictionary) -> void:
	ev["type"] = "use"
	ev["rid"] = race_id
	if is_host:
		_broadcast(ev)
	else:
		_send_host(ev)

func host_send_results(rows: Array) -> void:
	in_race = false
	_broadcast({"type": "results", "rid": race_id, "rows": rows})
	push_roster()

func _send_peer(pid: String, m: Dictionary) -> void:
	if _js:
		_js.send(pid, JSON.stringify(m))

func _broadcast(m: Dictionary) -> void:
	if _js:
		_js.broadcast(JSON.stringify(m))

func _send_host(m: Dictionary) -> void:
	_broadcast(m) # 加入者只有一條連線，就是房主

# ------------------------------------------------------------ 收訊
func _process(dt: float) -> void:
	_check_go(dt)
	if not _js or not is_online and pending_code == "" and room_code == "":
		return
	var raw := str(_js.pollEvents())
	if raw == "":
		return
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_ARRAY:
		return
	for ev in parsed:
		if typeof(ev) == TYPE_DICTIONARY:
			_on_event(ev)

func _on_event(ev: Dictionary) -> void:
	var pid := str(ev.get("peerId", ev.get("from", "")))
	match str(ev.get("event", "")):
		"code":
			var code := parse_code(str(ev.get("text", "")))
			if code == "":
				status_text = "讀到的內容不是遊戲房號，請再試一次"
				room_updated.emit()
			else:
				join_room(code, GameData.selected_racer)
		"scan_error":
			status_text = "無法開啟相機，請允許相機權限，或改用輸入房號"
			room_updated.emit()
		"host_open":
			if is_host and not connected:
				connected = true
				push_roster()
		"host_taken":
			if is_host:
				host_room(GameData.selected_racer, _note)
		"host_error":
			if is_host and not connected:
				status_text = "連不上配對伺服器，請檢查網路後按「返回」再進來"
				room_updated.emit()
		"joined":
			connected = true
			status_text = "已連上房主，等待房間資料…"
			room_updated.emit()
		"join_fail":
			_join_failed("找不到這個房間，請確認房號與房主還在線" if str(ev.get("reason")) == "peer-unavailable" else "連線失敗，請確認網路後再試")
		"host_lost":
			_on_host_lost()
		"peer_join":
			_on_peer_join(pid, ev)
		"peer_leave":
			_on_peer_leave(pid)
		"msg", "fast":
			var m = JSON.parse_string(str(ev.get("data", "")))
			if typeof(m) == TYPE_DICTIONARY:
				if is_host:
					_host_msg(pid, m)
				else:
					_client_msg(m)

func _join_failed(why: String) -> void:
	host_room(GameData.selected_racer, why + "（已先幫你開新房間）")

func _on_host_lost() -> void:
	if is_host or not is_online:
		return
	var racing := in_race
	leave_room()
	if racing:
		host_lost.emit()
	else:
		host_room(GameData.selected_racer, "房主已離開（已先幫你開新房間）")

func _on_peer_join(pid: String, ev: Dictionary) -> void:
	var why := ""
	if int(ev.get("ver", 0)) != VERSION:
		why = "雙方遊戲版本不同，請重新整理網頁"
	elif in_race:
		why = "對方正在比賽中，請稍後再加入"
	elif human_players.size() >= MAX_HUMANS:
		why = "房間已滿（最多 4 位）"
	if why != "":
		_send_peer(pid, {"type": "reject", "why": why})
		_js.kick(pid)
		return
	for s in range(1, MAX_HUMANS):
		if not human_players.has(s):
			human_players[s] = {"name": "玩家 %d" % (s + 1), "racer": _free_racer(str(ev.get("racer", ""))), "peer_id": pid}
			break
	push_roster()

func _on_peer_leave(pid: String) -> void:
	var s := _slot_of_peer(pid)
	if s <= 0:
		return
	var h: Dictionary = human_players[s]
	human_players.erase(s)
	_peer_state.erase(s)
	_broadcast({"type": "left", "slot": s, "name": h["name"], "racer": h["racer"]})
	player_left.emit(s, h["name"], h["racer"])
	push_roster()

func _host_msg(pid: String, m: Dictionary) -> void:
	var slot := _slot_of_peer(pid) # 以連線身分認人，不採信對方自報的車手
	if slot <= 0:
		return
	var racer: String = human_players[slot]["racer"]
	match str(m.get("type", "")):
		"racer":
			if not in_race:
				_apply_racer_change(slot)
		"loaded":
			if int(m.get("rid", -1)) == race_id:
				_loaded[slot] = true
		"st":
			if in_race and int(m.get("rid", -1)) == race_id and _fresh(pid, m):
				var rows = m.get("r", [])
				if typeof(rows) == TYPE_ARRAY and rows.size() == 1 and typeof(rows[0]) == TYPE_ARRAY and rows[0].size() > 0 and str(rows[0][0]) == racer:
					states_received.emit(rows, -1.0, -1.0)
		"use":
			if in_race and int(m.get("rid", -1)) == race_id and str(m.get("id", "")) == racer and GameData.ITEMS.has(str(m.get("item", ""))):
				for s in human_players:
					if s != 0 and s != slot:
						_send_peer(human_players[s]["peer_id"], m)
				item_used.emit(m)

func _client_msg(m: Dictionary) -> void:
	var same: bool = int(m.get("rid", -1)) == race_id
	match str(m.get("type", "")):
		"reject":
			_join_failed(str(m.get("why", "無法加入")))
		"roster":
			_read_humans(m.get("humans", {}))
			local_slot = int(m.get("slot", local_slot))
			room_track = str(m.get("track", room_track))
			room_difficulty = str(m.get("diff", room_difficulty))
			if human_players.has(local_slot):
				GameData.selected_racer = human_players[local_slot]["racer"]
			status_text = "已加入房間 %s（真人 %d / 4），等待房主開始" % [room_code, human_players.size()]
			room_updated.emit()
		"start_race":
			_read_humans(m.get("humans", {}))
			race_id = int(m.get("rid", 0))
			race_order = m.get("order", [])
			room_track = str(m.get("track", room_track))
			room_difficulty = str(m.get("difficulty", room_difficulty))
			_begin_race()
			race_start_received.emit(m)
		"go":
			if same and _go_msec < 0:
				_go_msec = Time.get_ticks_msec()
				go_received.emit()
		"st":
			if same and in_race and _fresh("host", m):
				states_received.emit(m.get("r", []), float(m.get("t", 0.0)), float(m.get("w", -1.0)))
		"use":
			if same and in_race and GameData.ITEMS.has(str(m.get("item", ""))):
				item_used.emit(m)
		"left":
			human_players.erase(int(m.get("slot", -1)))
			player_left.emit(int(m.get("slot", -1)), str(m.get("name", "")), str(m.get("racer", "")))
			room_updated.emit()
		"results":
			if same and in_race:
				in_race = false
				results_received.emit(m.get("rows", []))

# 位置封包可能亂序抵達，只採用比較新的
func _fresh(who: String, m: Dictionary) -> bool:
	var n := int(m.get("n", 0))
	if n <= int(_last_seq.get(who, 0)):
		return false
	_last_seq[who] = n
	return true

# JSON 會把數字鍵變成字串，這裡轉回整數
func _read_humans(d) -> void:
	if typeof(d) != TYPE_DICTIONARY:
		return
	human_players = {}
	for k in d:
		human_players[int(str(k))] = d[k]
