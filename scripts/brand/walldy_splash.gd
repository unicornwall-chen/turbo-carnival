extends Control
## WALLDY STUDIO 開機動畫（全線條，約 3.9 秒）
## 可整支搬到其他 Godot 4 專案：只需要這個檔＋對應音效（見 PALETTES 的 jingle）
## style："classic" 經典版（深夜底）、"dream" 夢幻版（粉彩、蝴蝶結、愛心）
## 用法：new() → 設 style、sound → add_child，播完或點一下跳過後會發出 finished
## 橫式／直式依畫面比例自動排版

signal finished

# mane 四色＝一家四口
const PALETTES := {
	"classic": {"bg": Color("150e2b"), "line": Color("fff1dc"), "horn": Color("ffd45e"), "star": Color("fff6da"), "ring": Color("ffe4a0"), "dot": Color("fff0dc"), "bow": Color("fff1dc"),
		"mane": [Color("ff7f8c"), Color("ffb95a"), Color("4fdcc6"), Color("6aaeff")], "glint": Color("ffe8aa"), "core": Color("fff8e1"), "fade": Color.BLACK, "jingle": "res://assets/audio/jingle_walldy.ogg"},
	"dream": {"bg": Color("ffe6ef"), "line": Color("d24c86"), "horn": Color("e39a12"), "star": Color("e8960c"), "ring": Color("f2629a"), "dot": Color("e26ea0"), "bow": Color("8a74e6"),
		"mane": [Color("f2629a"), Color("f08a4b"), Color("2fb3a0"), Color("8a74e6")], "glint": Color("ffb05c"), "core": Color("ffb05c"), "fade": Color(1.0, 0.94, 0.99), "jingle": "res://assets/audio/jingle_walldy_dream.ogg"},
}
const FADE_AT := 3.5
const FADE := 0.35

# 獨角獸線稿（100×100 座標）
const HEAD := "M30 97C26 76 27 52 38 37C41 33 44 30 47 28L46 13L57 24C63 27 68 33 71 40L86 62C90 68 88 76 81 78C75 80 70 77 66 73C62 72 59 71 57 69C57 79 61 88 67 97"
# [路徑, 開始秒, 長度秒, 顏色（0~3 鬃毛、h 獨角、s 獨角細紋、b 主線）]
const STROKES := [
	["M46 28C36 21 25 27 23 39C28.5 35.6 33.5 35.4 37.6 37.2", 0.85, 0.45, "0"],
	["M26 37.4C17 40 12.5 48 14 57C19.5 52.6 25.5 51.6 30.2 53.2", 0.98, 0.45, "1"],
	["M17.6 54.4C11.5 60 9.5 68 12.6 77C17.5 72.6 23.5 71.4 28.2 72.8", 1.11, 0.45, "2"],
	["M15.6 74.8C12.4 82 12.6 90 16.6 97", 1.24, 0.35, "3"],
	["M51 18.4C55.5 25 56.6 32 55 39C58 34.4 62 32.4 66.6 33", 1.05, 0.4, "0"],
	["M60.4 25.4L86 2L70.4 38", 1.25, 0.42, "h"],
	["M64.6 21.7Q70 22.4 74.2 29", 1.48, 0.16, "s"],
	["M70.4 16.3Q74.8 17 77.8 21", 1.54, 0.16, "s"],
	["M76.2 11Q79.4 11.4 81.4 13", 1.6, 0.16, "s"],
	["M60.4 48.6C62.2 52.2 66.4 52.2 68.6 48.8", 1.5, 0.25, "b"],
	["M80 65.4C81.4 66.4 81.9 67.8 81.4 69.4", 1.58, 0.15, "b"],
	["M83.6 74.2C80.6 74.8 78 74 75.8 72.2", 1.6, 0.2, "b"],
	["M57 69C54.6 65.6 54.4 61.6 56 58", 1.5, 0.25, "b"],
]
# 夢幻版加筆：鬃毛捲線、睫毛
const DREAM := [
	["M30.5 43.4C24.6 44 20.4 47.6 19.4 52.4", 1.15, 0.35, "1"],
	["M26.6 61C20.8 62.4 17.2 67 17 72.6", 1.28, 0.35, "2"],
	["M24.4 78.4C20.4 84 20.4 91 23.2 97", 1.38, 0.35, "3"],
	["M61.2 50L59 52.2", 1.66, 0.14, "b"], ["M64.5 51.3L64.3 54.2", 1.7, 0.14, "b"], ["M67.8 50L70 52.2", 1.74, 0.14, "b"],
]
# 蝴蝶結（內部用底色蓋住後面的線，才不會雜亂）
const BOW := [
	["M41 34C33 22 23.5 23 24.5 31C25.5 39.5 34 40 41 34", 1.35, 0.4],
	["M41 34C43 20.5 52.5 16.5 55.5 23.5C58 31 50.5 37 41 34", 1.45, 0.4],
	["M40 35C37.6 41 34 45 29.6 47.2L37.2 48.4C40 44 41.4 39.6 41.6 35.4L40 35", 1.55, 0.35],
	["M42.4 35.2C44.4 40 47.4 43.6 51.8 45.6L44.8 48C42.4 44 41.4 39.4 41.4 35.4L42.4 35.2", 1.6, 0.35],
]
# 飄浮小圖案：[形狀, x, y, 大小, 顏色]
const FLOATS := [["heart", 2, 26, 4.6, "0"], ["star", 16, 9, 3.6, "h"], ["dot", 33, 4, 1.7, "3"], ["heart", 101, 24, 3.8, "3"], ["star", 105, 46, 3.8, "1"], ["heart", 97, 74, 5.0, "0"],
	["dot", 3, 52, 1.9, "2"], ["star", 0, 74, 3.2, "3"], ["dot", 86, 90, 1.7, "2"], ["dot", 108, 62, 1.3, "0"], ["dot", 8, 40, 1.1, "1"]]
# 單線字：[x 偏移, 筆畫…]（字高 10）
const WALLDY := [[0.0, "M0 0L3 10L6 1.6L9 10L12 0"], [14.6, "M0 10L4.5 0L9 10", "M1.9 6.7L7.1 6.7"], [27.2, "M0 0L0 10L5.8 10"], [36.6, "M0 0L0 10L5.8 10"], [46.0, "M0 10L0 0L3 0C10.4 0 10.4 10 3 10L0 10"], [57.0, "M0 0L4.5 5.2L9 0", "M4.5 5.2L4.5 10"]]
const WALLDY_W := 66.0
const STUDIO := [[0.0, "M6.1 1.7C5.2 0.5 4.1 0 3.1 0C-0.8 0 -0.8 4.5 3.1 5C7.3 5.5 7.2 10 3.1 10C1.7 10 0.6 9.4 0 8.2"], [12.8, "M0 0L7 0", "M3.5 0L3.5 10"], [26.3, "M0 0L0 6.4C0 11.2 7.4 11.2 7.4 6.4L7.4 0"], [40.7, "M0 10L0 0L3 0C10.4 0 10.4 10 3 10L0 10"], [55.7, "M0 0L0 10"], [62.2, "M4.8 0C-1.6 0 -1.6 10 4.8 10C11.2 10 11.2 0 4.8 0"]]
const STUDIO_W := 71.8
const STUDIO_K := 0.4

var style := "classic"
var sound := true
var t := 0.0
var frozen := false          # 測試截圖用：停住時間
var _done := false
var _c: Dictionary
var _head: Dictionary
var _dream: Array = []
var _bow: Array = []
var _floats: Array = []
var _ring_heart: PackedVector2Array
var _strokes: Array = []
var _walldy: Array = []
var _studio: Array = []
var _rules: Array = []
var _glint: GradientTexture2D
var _player: AudioStreamPlayer

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_c = PALETTES[style]
	_head = _path(HEAD)
	if style == "dream":
		for e in DREAM:
			_dream.append([_path(e[0]), e[1], e[2], e[3]])
		_dream.append([_shape("heart", 70, 62.5, 2.7), 1.75, 0.35, "0"])
		for e in BOW:
			_bow.append([_path(e[0]), e[1], e[2]])
		_bow.append([_shape("dot", 41.2, 33.6, 3.0), 1.68, 0.25])
		for e in FLOATS:
			_floats.append([_shape(e[0], e[1], e[2], e[3]), e[4]])
		_ring_heart = _shape("heart", 0, 0, 1).p
	for s in STROKES:
		_strokes.append(_path(s[0]))
	_walldy = _letters(WALLDY)
	_studio = _letters(STUDIO)
	if style == "dream":
		_walldy[1][1][1] = _shape("heart", 4.5, 7, 1.75)   # A 的橫槓換成愛心
	_rules = [_path("M13.6 16.6L0 16.6"), _path("M52.4 16.6L66 16.6")]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 1.0])
	g.colors = PackedColorArray([Color(_c.core, 0.95), Color(_c.glint, 0.5), Color(_c.glint, 0.0)])
	_glint = GradientTexture2D.new()
	_glint.gradient = g
	_glint.width = 128
	_glint.height = 128
	_glint.fill = GradientTexture2D.FILL_RADIAL
	_glint.fill_from = Vector2(0.5, 0.5)
	_glint.fill_to = Vector2(1.0, 0.5)
	if sound and ResourceLoader.exists(_c.jingle):
		_player = AudioStreamPlayer.new()
		_player.stream = load(_c.jingle)
		_player.volume_db = -4.0
		add_child(_player)
		_player.play()

func _process(delta: float) -> void:
	if frozen or _done:
		return
	t += minf(delta, 0.05)   # 剛開遊戲時會頓一下，限制單格時間才不會跳過開頭
	queue_redraw()
	if t >= FADE_AT + FADE:
		_done = true
		finished.emit()

func _input(e: InputEvent) -> void:
	var press: bool = (e is InputEventMouseButton or e is InputEventScreenTouch or e is InputEventKey) and e.is_pressed() and not e.is_echo()
	if press:
		get_viewport().set_input_as_handled()
		skip()

## 點一下跳過：快速淡出，不會硬切
func skip() -> void:
	if t >= FADE_AT or _done:
		return
	t = FADE_AT
	if _player:
		create_tween().tween_property(_player, "volume_db", -50.0, FADE * 0.9)

# ---------- 路徑 ----------
func _letters(src: Array) -> Array:
	var out: Array = []
	for l in src:
		var paths: Array = []
		for i in range(1, l.size()):
			paths.append(_path(l[i]))
		out.append([float(l[0]), paths])
	return out

## 封閉小圖案：heart 愛心、star 五角星、dot 圓圈
func _shape(kind: String, x: float, y: float, q: float) -> Dictionary:
	if kind == "heart":
		var f := func(a: float, b: float) -> String: return "%.3f %.3f" % [x + a * q, y + b * q]
		return _path("M" + f.call(0, 0.9) + "C" + " ".join([f.call(-1.5, 0), f.call(-1.05, -1), f.call(-0.5, -0.9)]) + "C" + " ".join([f.call(-0.2, -0.85), f.call(0, -0.6), f.call(0, -0.35)])
			+ "C" + " ".join([f.call(0, -0.6), f.call(0.2, -0.85), f.call(0.5, -0.9)]) + "C" + " ".join([f.call(1.05, -1), f.call(1.5, 0), f.call(0, 0.9)]))
	var pts := PackedStringArray()
	var n := 10 if kind == "star" else 28
	for i in n + 1:
		var v := Vector2.from_angle(-PI / 2.0 + TAU * i / n) * (q * 0.5 if kind == "star" and i % 2 else q)
		pts.append("%.3f %.3f" % [x + v.x, y + v.y])
	var o := _path("M" + "L".join(pts))
	if kind == "dot":
		o.c = PackedInt32Array()   # 圓圈沒有轉角
	return o

## 把 M／L／C／Q 路徑取樣成折線，並記下累積長度
func _path(d: String) -> Dictionary:
	var re := RegEx.create_from_string("([MLCQ])([^MLCQ]*)")
	var pts := PackedVector2Array()
	var corners := PackedInt32Array()
	for m in re.search_all(d):
		var n: PackedFloat64Array = m.get_string(2).strip_edges().split_floats(" ")
		var p: Array[Vector2] = []
		for i in range(0, n.size(), 2):
			p.append(Vector2(n[i], n[i + 1]))
		if pts.size() > 0:
			corners.append(pts.size() - 1)
		match m.get_string(1):
			"M", "L":
				pts.append(p[0])
			"C":
				var a := pts[-1]
				for i in range(1, 21):
					pts.append(a.bezier_interpolate(p[0], p[1], p[2], i / 20.0))
			"Q":
				var a := pts[-1]
				for i in range(1, 13):
					var k := i / 12.0
					pts.append(a.lerp(p[0], k).lerp(p[0].lerp(p[1], k), k))
	var acc := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		acc.append(acc[-1] + pts[i].distance_to(pts[i - 1]))
	return {"p": pts, "l": acc, "n": acc[-1], "c": corners}

func _at(o: Dictionary, s: float) -> Vector2:
	var i := clampi(o.l.bsearch(s), 1, o.p.size() - 1)
	return o.p[i - 1].lerp(o.p[i], clampf((s - o.l[i - 1]) / maxf(o.l[i] - o.l[i - 1], 0.0001), 0.0, 1.0))

# ---------- 繪製 ----------
static func _pr(x: float, a: float, d: float) -> float:
	return clampf((x - a) / d, 0.0, 1.0)

static func _io(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)

static func _rnd(n: int) -> float:
	return fposmod(sin(n * 127.1 + 311.7) * 43758.5453, 1.0)

## 畫出路徑 a～b 這一段；o0、k 是位移與縮放，w 是畫面上的線寬
func _stroke(o: Dictionary, a: float, b: float, col: Color, w: float, o0: Vector2, k: float, halo := 1.0) -> void:
	if b - a < 0.01:
		return
	var q := PackedVector2Array([o0 + _at(o, a) * k])
	var joints: Array[Vector2] = []
	for i in o.p.size():
		if o.l[i] > a + 0.001 and o.l[i] < b - 0.001:
			q.append(o0 + o.p[i] * k)
			if o.c.has(i):
				joints.append(q[-1])
	q.append(o0 + _at(o, b) * k)
	# 光暈：在轉角切段、兩端補半圓，尖角才不會刺出來
	var from := 0
	for i in range(1, q.size()):
		if i == q.size() - 1 or joints.has(q[i]):
			_glow(q.slice(from, i + 1), col, w, halo)
			from = i
	draw_polyline(q, col, w, true)
	for p in [q[0], q[-1]] + joints:   # 圓頭、圓角
		draw_circle(p, w * 0.5, col, true, -1.0, true)

## halo：光暈寬度，小圖案要縮小，不然裡面會糊成色塊
func _glow(q: PackedVector2Array, col: Color, w: float, halo: float) -> void:
	var a0 := (q[0] - q[1]).angle()
	var a1 := (q[-1] - q[-2]).angle()
	var c := Color(col, col.a * 0.05)
	if q[0].distance_to(q[1]) < 0.01 or q[-1].distance_to(q[-2]) < 0.01:
		return
	for g0 in [2.0, 3.0, 4.2, 5.6, 7.2]:
		var g: float = 1.0 + (g0 - 1.0) * halo
		draw_polyline(q, c, w * g)
		for e in [[q[0], a0], [q[-1], a1]]:
			var cap := PackedVector2Array()
			for i in 13:
				cap.append(e[0] + Vector2.from_angle(e[1] - PI / 2.0 + PI * i / 12.0) * w * g * 0.5)
			draw_colored_polygon(cap, c)

func _spark(p: Vector2, r: float) -> void:
	draw_texture_rect(_glint, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false)

func _col(k: String) -> Color:
	match k:
		"h", "s": return _c.horn
		"b": return _c.line
	return _c.mane[int(k)]

func _draw() -> void:
	var LINE: Color = _c.line
	var W := size.x
	var H := size.y
	draw_rect(Rect2(0, 0, W, H), _c.bg)
	var wide := W > H
	# 版面：c 標誌中心、s 標誌大小、ty 品牌名上緣、k 品牌名縮放
	var s := H * 0.56 if wide else minf(W * 0.76, H * 0.5)
	var c := Vector2(W / 2.0, H * (0.355 if wide else 0.39))
	var k := H * 0.0118 if wide else s * 0.01474
	var ty := H * 0.705 if wide else c.y + s * 0.645
	var u := s / 100.0
	var o0 := c - Vector2(s, s) / 2.0
	var w := u * 0.95

	for i in 26:   # 遠方小十字星
		var p := Vector2(_rnd(i) * W, _rnd(i + 70) * H)
		var r := (3.0 + _rnd(i + 3) * 6.0) * (0.7 + 0.3 * sin(t * 3.0 + i)) * minf(W, H) / 1080.0
		var sc := Color(_c.dot, (0.12 + 0.3 * _rnd(i + 9)) * _pr(t, 0, 0.7))
		draw_line(p - Vector2(r, 0), p + Vector2(r, 0), sc, 1.2, true)
		draw_line(p - Vector2(0, r), p + Vector2(0, r), sc, 1.2, true)

	# 一筆：左邊進場 → 頭部輪廓 → 右邊離場
	var ein := _path("M%f 97L30 97" % (-o0.x / u - 4.0))
	var eout := _path("M67 97L%f 97" % ((W - o0.x) / u + 4.0))
	var q := _pr(t, 0.1, 1.45)
	var d: float = (ein.n + _head.n + eout.n) * (0.35 * q + 0.65 * _io(q))
	_stroke(ein, clampf(d - ein.n * 0.9, 0.0, ein.n), minf(d, ein.n), LINE, w, o0, u)
	_stroke(_head, 0.0, clampf(d - ein.n, 0.0, _head.n), LINE, w, o0, u)
	_stroke(eout, eout.n * pow(_pr(t, 1.35, 0.5), 2.0), clampf(d - ein.n - _head.n, 0.0, eout.n), LINE, w, o0, u)
	for i in STROKES.size():
		var e: Array = STROKES[i]
		_stroke(_strokes[i], 0.0, _strokes[i].n * _io(_pr(t, e[1], e[2])), _col(e[3]), w * (0.75 if e[3] == "s" else 1.0), o0, u)
	for e in _dream:
		_stroke(e[0], 0.0, e[0].n * _io(_pr(t, e[1], e[2])), _col(e[3]), w * 0.8, o0, u, 0.35 if e[3] == "0" else 1.0)
	for e in _bow:
		var g := _pr(t, e[1], e[2])
		if g > 0.0:
			var poly := PackedVector2Array()
			for i in e[0].p.size() - 1:
				poly.append(o0 + e[0].p[i] * u)
			draw_colored_polygon(poly, Color(_c.bg, 1.0 - pow(1.0 - g, 3.0)))
			_stroke(e[0], 0.0, e[0].n * _io(g), _c.bow, w, o0, u)
	for i in _floats.size():
		var g := _io(_pr(t, 2.05 + i * 0.07, 0.4))
		_stroke(_floats[i][0], 0.0, _floats[i][0].n * g, _col(_floats[i][1]), w * 0.75, o0 + Vector2(0, 2.2 * (1.0 - g) + sin(t * 2.4 + i * 1.7) * 0.8) * u, u, 0.35)
	if t > 0.1 and t < 1.55:   # 筆尖的光
		var a: Vector2
		if d <= ein.n:
			a = _at(ein, d)
		elif d <= ein.n + _head.n:
			a = _at(_head, d - ein.n)
		else:
			a = _at(eout, d - ein.n - _head.n)
		_spark(o0 + a * u, 7.0 * u)

	# 角尖星光
	var z := _pr(t, 1.66, 0.8)
	if z > 0.0:
		var tip := o0 + Vector2(86, 2) * u
		var r := 3.2 + (20.0 * pow(maxf(0.0, sin(PI * minf(1.0, z * 1.05))), 1.5) if z < 1.0 else 0.5 * sin(t * 6.0))
		_spark(tip, (r * 0.8 + 3.0) * u)
		for i in 8:
			var dir := Vector2.from_angle(i * PI / 4.0 + z * 0.4 - 0.4)
			var R := r * (0.42 if i % 2 else 1.0) * u
			draw_line(tip + dir * R * 0.22, tip + dir * R, _c.star, w * (0.45 if i % 2 else 0.7), true)
		if z < 1.0:
			var grow := 1.0 - pow(1.0 - z, 3.0)
			if style == "dream":
				var hp := PackedVector2Array()
				for p in _ring_heart:
					hp.append(tip + p * (44.0 * grow + 0.1) * u)
				draw_polyline(hp, Color(_c.ring, 0.8 * (1.0 - z)), w * 0.7, true)
			else:
				draw_arc(tip, 52.0 * u * grow, 0, TAU, 96, Color(_c.ring, 0.55 * (1.0 - z)), w * 0.5, true)

	# WALLDY
	var n0 := Vector2(W / 2.0 - WALLDY_W * k / 2.0, ty)
	for i in _walldy.size():
		for j in _walldy[i][1].size():
			var o: Dictionary = _walldy[i][1][j]
			var g := _io(_pr(t, 1.85 + i * 0.09 + j * 0.16, 0.42))
			var lo := n0 + Vector2(_walldy[i][0] * k, 0)
			var heart: bool = style == "dream" and i == 1 and j == 1
			_stroke(o, 0.0, o.n * g, _c.mane[0] if heart else LINE, w * (0.8 if heart else 1.0), lo, k, 0.35 if heart else 1.0)
			if g > 0.0 and g < 1.0:
				_spark(lo + _at(o, o.n * g) * k, 3.4 * k)
	# STUDIO 與兩側細線
	for o in _rules:
		_stroke(o, 0.0, o.n * _io(_pr(t, 2.45, 0.45)), LINE, w * 0.6, n0, k)
	var s0 := n0 + Vector2((WALLDY_W - STUDIO_W * STUDIO_K) / 2.0, 14.6) * k
	for i in _studio.size():
		for j in _studio[i][1].size():
			var o: Dictionary = _studio[i][1][j]
			_stroke(o, 0.0, o.n * _io(_pr(t, 2.4 + i * 0.05 + j * 0.08, 0.35)), LINE, w * 0.72, s0 + Vector2(_studio[i][0] * STUDIO_K * k, 0), k * STUDIO_K)

	var f := _pr(t, FADE_AT, FADE)
	if f > 0.0:
		draw_rect(Rect2(0, 0, W, H), Color(_c.fade, f))
