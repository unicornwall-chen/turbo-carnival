extends Node

signal race_finished(results: Array)
signal exit_requested()

const ROAD_HALF := 10.0
const SHOULDER := 2.2        # 路緣外可以壓過去的緩衝帶，會減速但不會卡住
const BASE_SPEED := 36.0
const REVERSE_SPEED := 12.0
const MIN_TURN_RADIUS := 22.0
const KART_SHADER := preload("res://scripts/kart_sprite.gdshader")
const KART_RECTS := {"kart_fox_rear": Rect2(4, 4, 697, 700), "kart_fox_drift": Rect2(4, 4, 962, 881), "kart_penguin_rear": Rect2(26, 4, 541, 818), "kart_robot_rear": Rect2(38, 6, 495, 724), "kart_bear_rear": Rect2(5, 5, 527, 689), "kart_cat_rear": Rect2(12, 4, 489, 673), "kart_frog_rear": Rect2(5, 5, 687, 692), "kart_rabbit_rear": Rect2(11, 5, 621, 810), "kart_owl_rear": Rect2(19, 9, 538, 781)}
# 後輪上緣位置（車手圖高度比例）
const VIEW_WIDTH := 3.8 # 多角度圖以斜後視角的車寬為準，八台車大小才一致
const WHEEL_TOP := {"fox": 0.62, "penguin": 0.77, "robot": 0.74, "bear": 0.72, "cat": 0.73, "frog": 0.65, "rabbit": 0.73, "owl": 0.74}
const BRAKE_DECEL := 52.0 # 煞車減速度（放開油門的自然減速為 16.0）
const CURB_W := 1.35

var track_cfg: Dictionary = {}
var diff_cfg: Dictionary = {}
var tex := {}

var center := PackedVector2Array()
var tangents := PackedVector2Array()
var normals := PackedVector2Array()
var elev := PackedFloat32Array()
var cum := PackedFloat32Array()
var track_len := 0.0
var n_pts := 0

var racers := []
var player: Dictionary

var cam: Camera3D
var backdrop: MeshInstance3D
var world: Node3D

var item_boxes := []
var props := []
var puffs := []
var puff_pool := []
var projectiles := [] # {node, pos, dir, speed, owner_id, life, kind}
var smoke_hazards := [] # {nodes, pos, life, owner_id}

# Input
var touch_ids := {}
var key_left := false
var key_right := false
var key_gas := false
var key_drift := false
var key_brake := false
var key_item := false
var key_reverse := false
var item_btn_held := false
var item_just_pressed := false

# Race state
var race_time := 0.0
var countdown := 3.2
var last_count_int := 4
var started := false
var finished := false
var finish_delay := 0.0
var rocket_checked := false
var banner_text := ""
var banner_timer := 0.0
var banner_color := Color(1.0, 0.92, 0.25)

var cam_yaw := 0.0
var cam_pos := Vector3.ZERO
var cam_side := 0.0
var cam_shake := 0.0
var cam_fov := 60.0
var boost_pads := []         # {pos, idx, dir}
var skid_mm: MultiMesh
var skid_i := 0
var speed_lines: ColorRect
var lbl_speed: Label

# HUD
var hud: CanvasLayer
var lbl_pos: Label
var lbl_lap: Label
var lbl_time: Label
var lbl_track: Label
var lbl_count: Label
var lbl_banner: Label
var minimap: Control
var boost_bar: Control
var touch_ui: Control
var item_tex_rect: TextureRect
var item_label: Label
var pause_panel: PanelContainer
var paused := false

# Online sync
var online := false          # 本場是連線比賽（斷線後會轉成 false，改單機繼續）
var waiting_go := false      # 等所有玩家載入完成
var net_accum := 0.0
var end_deadline := -1.0     # 房主：第一位真人完賽後的等待截止時間
var wait_left := -1.0        # 畫面顯示用的剩餘等待秒數
const NET_SEND := 0.066
const END_WAIT := 30.0

# Demo / screenshot capture
var autopilot := false
var show_touch := true
var demo_shot_path := ""
var demo_shot_frame := -1
var demo_frame_count := 0
var force_drift := false
var force_drift_dir := -1.0

var font_bold: Font
var font_med: Font

func _ready() -> void:
	online = GameData.mode == "online" and NetworkManager.in_race
	font_bold = load("res://assets/fonts/GenSenRounded2TW-B.otf")
	font_med = load("res://assets/fonts/GenSenRounded2TW-M.otf")
	track_cfg = GameData.get_track(GameData.selected_track)
	diff_cfg = GameData.DIFFICULTIES.get(GameData.selected_difficulty, GameData.DIFFICULTIES["100cc"])
	load_textures()
	build_track()
	build_world()
	build_racers()
	build_hud()
	update_camera(0.016, true)
	AudioManager.play_bgm("bgm_race2" if track_cfg.get("cup", "") == "wonder_cup" else "bgm_race")

	if online:
		waiting_go = true
		NetworkManager.states_received.connect(_on_net_states)
		NetworkManager.item_used.connect(_on_net_item)
		NetworkManager.player_left.connect(_on_net_player_left)
		NetworkManager.results_received.connect(_on_net_results)
		NetworkManager.host_lost.connect(_on_net_host_lost)
		update_hud()
		# 先畫出兩個畫格（貼圖與著色器就緒）再回報載入完成
		await get_tree().process_frame
		await get_tree().process_frame
		if online:
			NetworkManager.notify_loaded()

func load_textures() -> void:
	var core := [
		"blob_shadow", "puff", "puff_cloud", "item_box_face",
		"kart_fox_rear", "kart_fox_drift", "kart_frog_rear", "kart_rabbit_rear",
		"kart_penguin_rear", "kart_bear_rear", "kart_cat_rear", "kart_robot_rear", "kart_owl_rear",
	]
	for n in core:
		tex[n] = load("res://assets/" + n + ".png")
	# 多角度車手圖（斜後、側面、斜前、正面，車頭朝右）：有圖的車手才啟用
	for rc in GameData.RACERS:
		for v in range(1, 5):
			var key := "kart_%s_v%d" % [rc["id"], v]
			if ResourceLoader.exists("res://assets/" + key + ".png"):
				tex[key] = load("res://assets/" + key + ".png")

	tex["road_tex"] = load(track_cfg["road_tex"])
	tex["ground_tex"] = load(track_cfg["ground_tex"])
	tex["bg_pano"] = load(track_cfg["pano_tex"])

	if track_cfg.get("is_candy", false):
		for cn in [
			"prop_house_pink", "prop_house_purple", "prop_tower", "prop_lollipop",
			"prop_chocotree", "prop_gumdrops", "prop_gumdrop_tree",
			"prop_cone_pink", "prop_cone_purple_blue", "prop_gumdrop_hill",
			"prop_gum_red", "prop_gum_orange", "prop_gum_purple", "prop_gum_green"
		]:
			tex[cn] = load("res://assets/" + cn + ".png")
	else:
		for pentry in track_cfg.get("props", []):
			var ppath: String = pentry[0]
			tex[ppath] = load(ppath)

	for item_k in GameData.ITEMS:
		tex["item_" + item_k] = load(GameData.ITEMS[item_k]["icon"])

func build_track() -> void:
	var ctrl: Array = track_cfg["ctrl"]
	var raw := PackedVector2Array()
	var m := ctrl.size()
	for i in m:
		var p0: Vector2 = ctrl[(i - 1 + m) % m]
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[(i + 1) % m]
		var p3: Vector2 = ctrl[(i + 2) % m]
		for k in 24:
			var t := float(k) / 24.0
			var t2 := t * t
			var t3 := t2 * t
			var p: Vector2 = 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			raw.append(p)
	var total := 0.0
	for i in raw.size():
		total += raw[i].distance_to(raw[(i + 1) % raw.size()])
	var step := 1.5
	n_pts = int(round(total / step))
	step = total / n_pts
	var pts := PackedVector2Array()
	var travelled := 0.0
	pts.append(raw[0])
	var next_d := step
	var i2 := 0
	while pts.size() < n_pts:
		var a := raw[i2 % raw.size()]
		var b := raw[(i2 + 1) % raw.size()]
		var L := a.distance_to(b)
		if travelled + L >= next_d:
			var t := (next_d - travelled) / L
			pts.append(a.lerp(b, t))
			next_d += step
		else:
			travelled += L
			i2 += 1
	center = _soften_corners(pts)
	n_pts = center.size()
	cum.resize(n_pts)
	elev.resize(n_pts)
	var emul: float = float(track_cfg.get("elev_mul", 1.0))
	var c := 0.0
	for i in n_pts:
		cum[i] = c
		c += center[i].distance_to(center[(i + 1) % n_pts])
		var ph := TAU * float(i) / float(n_pts)
		var h1 := 3.4 * (1.0 - cos(ph * 2.0)) * 0.5
		var h2 := 2.4 * sin(ph * 2.0 - 0.35)
		elev[i] = max(0.0, (h1 + max(0.0, h2)) * emul)
	track_len = c
	for i in n_pts:
		var t := (center[(i + 1) % n_pts] - center[(i - 1 + n_pts) % n_pts]).normalized()
		tangents.append(t)
		normals.append(Vector2(-t.y, t.x))

# 把過急的彎修順：反覆平滑到最小轉彎半徑足夠為止
func _soften_corners(p: PackedVector2Array) -> PackedVector2Array:
	var n := p.size()
	for pass_i in 60:
		var min_r := 1e9
		for i in n:
			var a := p[(i - 4 + n) % n]; var b := p[i]; var c := p[(i + 4) % n]
			var area: float = abs((b - a).cross(c - a)) * 0.5
			if area > 0.0001:
				min_r = min(min_r, a.distance_to(b) * b.distance_to(c) * a.distance_to(c) / (4.0 * area))
		if min_r >= MIN_TURN_RADIUS:
			break
		for _k in 12:
			var q := PackedVector2Array(); q.resize(n)
			for i in n:
				q[i] = p[i] * 0.5 + (p[(i - 1 + n) % n] + p[(i + 1) % n]) * 0.25
			p = q
	return p

func nearest_index(p: Vector2, hint: int = -1) -> int:
	var best_i := 0
	var best_d := 1e18
	if hint >= 0:
		for off in range(-22, 23):
			var j := (hint + off + n_pts) % n_pts
			var d := p.distance_squared_to(center[j])
			if d < best_d:
				best_d = d
				best_i = j
		return best_i
	for i in n_pts:
		var d := p.distance_squared_to(center[i])
		if d < best_d:
			best_d = d
			best_i = i
	return best_i

func lateral_of(p: Vector2, i: int) -> float:
	return (p - center[i]).dot(normals[i])

func height_at(p: Vector2, i: int) -> float:
	var seg_len := track_len / float(n_pts)
	var along := (p - center[i]).dot(tangents[i])
	if along >= 0.0:
		var frac: float = clamp(along / seg_len, 0.0, 1.0)
		return lerp(elev[i], elev[(i + 1) % n_pts], frac)
	else:
		var frac: float = clamp(-along / seg_len, 0.0, 1.0)
		return lerp(elev[i], elev[(i - 1 + n_pts) % n_pts], frac)

func mat_tex(t: Texture2D, unshaded := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func build_world() -> void:
	world = Node3D.new()
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.light_color = track_cfg["sun_color"]
	sun.light_energy = float(track_cfg.get("sun_energy", 1.25))
	sun.rotation_degrees = Vector3(-42, 35, 0)
	sun.shadow_enabled = false
	world.add_child(sun)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = track_cfg["bg_color"]
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = track_cfg["ambient"]
	env.ambient_light_energy = float(track_cfg.get("ambient_energy", 0.90))
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.92
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.99
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.08
	we.environment = env
	world.add_child(we)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2600, 2600)
	ground.mesh = pm
	var gm := mat_tex(tex["ground_tex"])
	gm.uv1_scale = Vector3(190, 190, 1)
	gm.albedo_color = Color(0.96, 0.94, 0.92)
	ground.material_override = gm
	ground.position = Vector3(0, -0.35, 0)
	world.add_child(ground)

	build_road()
	build_bridges()
	build_motion_cues()
	build_boost_pads()
	build_props()
	if GameData.mode != "time_trial":
		build_items()

	cam = Camera3D.new()
	cam.fov = 56.0
	cam.near = 0.1
	cam.far = 2200.0
	world.add_child(cam)
	cam.current = true

	build_backdrop()

func build_backdrop() -> void:
	var R := 650.0
	var H := 2600.0
	var cm := CylinderMesh.new()
	cm.top_radius = R
	cm.bottom_radius = R
	cm.height = H
	cm.radial_segments = 128
	cm.rings = 8
	cm.cap_top = false
	cm.cap_bottom = false
	backdrop = MeshInstance3D.new()
	backdrop.mesh = cm
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, depth_draw_never;
uniform sampler2D pano : repeat_enable, filter_linear_mipmap;
varying vec2 muv;
varying float vy;
void vertex() {
	muv = UV;
	vy = VERTEX.y;
}
void fragment() {
	float u = muv.x * 2.0 + 0.12;
	float el = atan(vy, 650.0);
	float v = clamp(0.525 - el * 1.15, 0.002, 0.998);
	vec3 col = texture(pano, vec2(u, v)).rgb;
	ALBEDO = col;
}
"""
	m.shader = sh
	m.set_shader_parameter("pano", tex["bg_pano"])
	m.render_priority = -100
	backdrop.material_override = m
	backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	backdrop.extra_cull_margin = 2000.0
	world.add_child(backdrop)

func build_road() -> void:
	# 1. Embankments
	var em := SurfaceTool.new()
	em.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side_v in [1.0, -1.0]:
		var side: float = side_v
		for i in n_pts:
			var j0 := i
			var j1 := (i + 1) % n_pts
			var c0 := center[j0]; var n0 := normals[j0]; var y0 := elev[j0]
			var c1 := center[j1]; var n1 := normals[j1]; var y1 := elev[j1]
			var in0 := c0 + n0 * side * (ROAD_HALF + CURB_W - 0.1)
			var mid0 := c0 + n0 * side * (ROAD_HALF + CURB_W + 5.0)
			var out0 := c0 + n0 * side * (ROAD_HALF + CURB_W + 17.0)
			var in1 := c1 + n1 * side * (ROAD_HALF + CURB_W - 0.1)
			var mid1 := c1 + n1 * side * (ROAD_HALF + CURB_W + 5.0)
			var out1 := c1 + n1 * side * (ROAD_HALF + CURB_W + 17.0)
			var v0 := cum[j0] / 8.0
			var v1 := (cum[j1] if j1 > 0 else track_len) / 8.0
			var p_in0 := Vector3(in0.x, y0 - 0.03, in0.y)
			var p_mid0 := Vector3(mid0.x, y0 - 0.12, mid0.y)
			var p_out0 := Vector3(out0.x, -0.36, out0.y)
			var p_in1 := Vector3(in1.x, y1 - 0.03, in1.y)
			var p_mid1 := Vector3(mid1.x, y1 - 0.12, mid1.y)
			var p_out1 := Vector3(out1.x, -0.36, out1.y)
			em.set_uv(Vector2(0.0, v0)); em.add_vertex(p_in0)
			em.set_uv(Vector2(0.6, v0)); em.add_vertex(p_mid0)
			em.set_uv(Vector2(0.0, v1)); em.add_vertex(p_in1)
			em.set_uv(Vector2(0.6, v0)); em.add_vertex(p_mid0)
			em.set_uv(Vector2(0.6, v1)); em.add_vertex(p_mid1)
			em.set_uv(Vector2(0.0, v1)); em.add_vertex(p_in1)
			em.set_uv(Vector2(0.6, v0)); em.add_vertex(p_mid0)
			em.set_uv(Vector2(2.0, v0)); em.add_vertex(p_out0)
			em.set_uv(Vector2(0.6, v1)); em.add_vertex(p_mid1)
			em.set_uv(Vector2(2.0, v0)); em.add_vertex(p_out0)
			em.set_uv(Vector2(2.0, v1)); em.add_vertex(p_out1)
			em.set_uv(Vector2(0.6, v1)); em.add_vertex(p_mid1)
	var emb_mi := MeshInstance3D.new()
	emb_mi.mesh = em.commit()
	var emb_m := mat_tex(tex["ground_tex"])
	emb_m.albedo_color = Color(0.95, 0.92, 0.90)
	emb_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	emb_mi.material_override = emb_m
	world.add_child(emb_mi)

	# 2. Road surface
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rep := 6.8
	var uw := 2.0 * ROAD_HALF / 6.8
	for i in n_pts + 1:
		var j := i % n_pts
		var c := center[j]; var n := normals[j]; var y := elev[j]
		var l := c + n * ROAD_HALF
		var r := c - n * ROAD_HALF
		var v := cum[j] / rep if i < n_pts else track_len / rep
		st.set_uv(Vector2(0, v)); st.add_vertex(Vector3(l.x, y, l.y))
		st.set_uv(Vector2(uw, v)); st.add_vertex(Vector3(r.x, y, r.y))
	for i in n_pts:
		var a := i * 2; var b := i * 2 + 1; var c2 := (i + 1) * 2; var d := (i + 1) * 2 + 1
		st.add_index(a); st.add_index(c2); st.add_index(b)
		st.add_index(b); st.add_index(c2); st.add_index(d)
	var road := MeshInstance3D.new()
	road.mesh = st.commit()
	var rm := mat_tex(tex["road_tex"])
	rm.albedo_color = Color(1.0, 0.99, 0.98)
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	road.material_override = rm
	world.add_child(road)

	# 3. 3D chunky striped curbs
	var col_a: Color = track_cfg["curb_a"]
	var col_b: Color = track_cfg["curb_b"]
	for side_v in [1.0, -1.0]:
		var side: float = side_v
		var cs := SurfaceTool.new()
		cs.begin(Mesh.PRIMITIVE_TRIANGLES)
		var stripe := 2.0
		var i := 0
		var k := 0
		while i < n_pts:
			var j2 := i
			var j3 := i + 1
			while j3 < n_pts and cum[j3 % n_pts] - cum[j2] < stripe:
				j3 += 1
			if j3 > n_pts: j3 = n_pts
			var base_col := col_a if k % 2 == 0 else col_b
			var top_col := base_col.lightened(0.06)
			var in_col := base_col.darkened(0.14)
			var out_col := base_col.darkened(0.24)
			var ja := j2 % n_pts; var jb := j3 % n_pts
			var ca := center[ja]; var na := normals[ja]; var ya := elev[ja]
			var cb := center[jb]; var nb := normals[jb]; var yb := elev[jb]
			var r0 := ROAD_HALF - 0.08; var r1 := ROAD_HALF + 0.18
			var r2 := ROAD_HALF + CURB_W - 0.18; var r3 := ROAD_HALF + CURB_W + 0.10
			var h := 0.44
			var a0 := Vector3((ca + na * side * r0).x, ya - 0.01, (ca + na * side * r0).y)
			var a1 := Vector3((ca + na * side * r1).x, ya + h, (ca + na * side * r1).y)
			var a2 := Vector3((ca + na * side * r2).x, ya + h * 0.95, (ca + na * side * r2).y)
			var a3 := Vector3((ca + na * side * r3).x, ya - 0.06, (ca + na * side * r3).y)
			var b0 := Vector3((cb + nb * side * r0).x, yb - 0.01, (cb + nb * side * r0).y)
			var b1 := Vector3((cb + nb * side * r1).x, yb + h, (cb + nb * side * r1).y)
			var b2 := Vector3((cb + nb * side * r2).x, yb + h * 0.95, (cb + nb * side * r2).y)
			var b3 := Vector3((cb + nb * side * r3).x, yb - 0.06, (cb + nb * side * r3).y)
			for v in [a0, a1, b0, a1, b1, b0]:
				cs.set_color(in_col); cs.add_vertex(v)
			for v in [a1, a2, b1, a2, b2, b1]:
				cs.set_color(top_col); cs.add_vertex(v)
			for v in [a2, a3, b2, a3, b3, b2]:
				cs.set_color(out_col); cs.add_vertex(v)
			i = j3
			k += 1
		var curb := MeshInstance3D.new()
		curb.mesh = cs.commit()
		var cm := StandardMaterial3D.new()
		cm.vertex_color_use_as_albedo = true
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cm.cull_mode = BaseMaterial3D.CULL_DISABLED
		curb.material_override = cm
		world.add_child(curb)

	# 4. Crisp outer edge lines + center dashes + checkered start/finish line
	var sl := SurfaceTool.new()
	sl.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side_v in [1.0, -1.0]:
		var side: float = side_v
		for i in n_pts:
			var j0 := i; var j1 := (i + 1) % n_pts
			var c0 := center[j0]; var n0 := normals[j0]; var y0 := elev[j0] + 0.03
			var c1 := center[j1]; var n1 := normals[j1]; var y1 := elev[j1] + 0.03
			var p0 := c0 + n0 * side * (ROAD_HALF - 0.42)
			var p1 := c0 + n0 * side * (ROAD_HALF - 0.14)
			var p2 := c1 + n1 * side * (ROAD_HALF - 0.42)
			var p3 := c1 + n1 * side * (ROAD_HALF - 0.14)
			for v in [Vector3(p0.x,y0,p0.y), Vector3(p1.x,y0,p1.y), Vector3(p2.x,y1,p2.y), Vector3(p1.x,y0,p1.y), Vector3(p3.x,y1,p3.y), Vector3(p2.x,y1,p2.y)]:
				sl.add_vertex(v)
	for i in range(0, n_pts, 6):
		for d in 3:
			var j0 := (i + d) % n_pts; var j1 := (j0 + 1) % n_pts
			var c0 := center[j0]; var n0 := normals[j0]; var y0 := elev[j0] + 0.03
			var c1 := center[j1]; var n1 := normals[j1]; var y1 := elev[j1] + 0.03
			var p0 := c0 - n0 * 0.16; var p1 := c0 + n0 * 0.16
			var p2 := c1 - n1 * 0.16; var p3 := c1 + n1 * 0.16
			for v in [Vector3(p0.x,y0,p0.y), Vector3(p1.x,y0,p1.y), Vector3(p2.x,y1,p2.y), Vector3(p1.x,y0,p1.y), Vector3(p3.x,y1,p3.y), Vector3(p2.x,y1,p2.y)]:
				sl.add_vertex(v)
	# 路邊短橫線：高速時往後飛掠，速度感最明顯
	for i in range(0, n_pts, 3):
		for side_v in [1.0, -1.0]:
			_road_quad(sl, i, side_v * (ROAD_HALF - 1.55), 0.75, 0.32)
	var lines_mi := MeshInstance3D.new()
	lines_mi.mesh = sl.commit()
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.99, 0.97, 0.93, 0.92)
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	lines_mi.material_override = lm
	world.add_child(lines_mi)

	# Checkered start/finish line at idx=0
	var sf := SurfaceTool.new()
	sf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_s := center[0]; var n_s := normals[0]; var t_s := tangents[0]; var y_s := elev[0] + 0.04
	var rows := 3; var cols := 10
	var cell_w := (ROAD_HALF * 2.0) / float(cols)
	var cell_l := 1.15
	for r in rows:
		for col in cols:
			var col_c := Color(0.12, 0.12, 0.16) if (r + col) % 2 == 0 else Color(0.98, 0.98, 0.96)
			var u0 := -ROAD_HALF + col * cell_w
			var u1 := u0 + cell_w
			var v0 := (r - 1.5) * cell_l
			var v1 := v0 + cell_l
			var q0 := c_s + n_s * u0 + t_s * v0
			var q1 := c_s + n_s * u1 + t_s * v0
			var q2 := c_s + n_s * u0 + t_s * v1
			var q3 := c_s + n_s * u1 + t_s * v1
			for v in [Vector3(q0.x,y_s,q0.y), Vector3(q1.x,y_s,q1.y), Vector3(q2.x,y_s,q2.y), Vector3(q1.x,y_s,q1.y), Vector3(q3.x,y_s,q3.y), Vector3(q2.x,y_s,q2.y)]:
				sf.set_color(col_c); sf.add_vertex(v)
	var sf_mi := MeshInstance3D.new()
	sf_mi.mesh = sf.commit()
	var sfm := StandardMaterial3D.new()
	sfm.vertex_color_use_as_albedo = true
	sfm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sfm.cull_mode = BaseMaterial3D.CULL_DISABLED
	sf_mi.material_override = sfm
	world.add_child(sf_mi)

func _road_quad(st: SurfaceTool, i: int, lat: float, hw: float, hl: float) -> void:
	var c := center[i] + normals[i] * lat
	var n := normals[i] * hw; var t := tangents[i] * hl; var y := elev[i] + 0.035
	var a := c - n - t; var b := c + n - t; var d := c - n + t; var e := c + n + t
	for v in [a, b, d, b, e, d]:
		st.add_vertex(Vector3(v.x, y, v.y))

func _multi(mesh: Mesh, mat: Material, xf: Array, cols: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		if not cols.is_empty():
			mm.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	return mi

func signed_curve(i: int) -> float:
	# 正值＝左彎；數值為 1/半徑
	var a := tangents[(i - 4 + n_pts) % n_pts]; var b := tangents[(i + 4) % n_pts]
	return wrap_angle(atan2(b.x, b.y) - atan2(a.x, a.y)) / (8.0 * track_len / float(n_pts))

func build_motion_cues() -> void:
	# 1. 路旁彩柱：近距離等間隔掠過
	var pole := CapsuleMesh.new(); pole.radius = 0.24; pole.height = 1.5; pole.radial_segments = 10; pole.rings = 3
	var pm := StandardMaterial3D.new(); pm.vertex_color_use_as_albedo = true; pm.roughness = 0.6
	var xf := []; var cols := []
	var edge := ROAD_HALF + CURB_W + SHOULDER + 0.15
	for i in range(0, n_pts, 4):
		for side in [1.0, -1.0]:
			var p: Vector2 = center[i] + normals[i] * side * edge
			xf.append(Transform3D(Basis(), Vector3(p.x, elev[i] + 0.55, p.y)))
			cols.append(track_cfg["curb_a"] if (i / 4) % 2 == 0 else track_cfg["curb_b"])
	_multi(pole, pm, xf, cols)

	# 2. 彎道外側的方向箭頭牌
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 back : source_color; uniform vec4 fore : source_color;
varying float dir;
void vertex() { dir = COLOR.r > 0.5 ? 1.0 : -1.0; }
void fragment() {
	float x = (UV.x - 0.5) * dir;
	float v = fract(x * 2.0 - abs(UV.y - 0.5) * 0.9 - TIME * 1.4);
	vec2 e = min(UV, 1.0 - UV);
	vec3 c = mix(back.rgb, fore.rgb, smoothstep(0.42, 0.48, v) * (1.0 - smoothstep(0.92, 0.98, v)));
	ALBEDO = mix(vec3(1.0), c, step(0.05, min(e.x * 2.2, e.y)));
}
"""
	var sm := ShaderMaterial.new(); sm.shader = sh
	sm.set_shader_parameter("back", Color(0.15, 0.13, 0.22)); sm.set_shader_parameter("fore", Color(1.0, 0.80, 0.16))
	var board := QuadMesh.new(); board.size = Vector2(3.4, 1.5)
	xf = []; cols = []
	for i in range(0, n_pts, 7):
		var k := signed_curve(i)
		if abs(k) < 1.0 / 48.0: continue
		var out: float = -sign(k)
		var left := Vector2(-tangents[i].y, tangents[i].x)
		# normals 與車手左側的關係由切線決定，直接用左向量放到彎外側
		var lv := Vector2(tangents[i].y, -tangents[i].x)
		var p: Vector2 = center[i] + lv * out * (edge + 0.9)
		var back := -tangents[i]
		var bas := Basis.looking_at(Vector3(-back.x, 0, -back.y), Vector3.UP)
		xf.append(Transform3D(bas, Vector3(p.x, elev[i] + 1.95, p.y)))
		cols.append(Color(0, 0, 0) if k > 0.0 else Color(1, 0, 0))
	if not xf.is_empty():
		_multi(board, sm, xf, cols)

	# 3. 起點拱門
	var c0 := center[3]; var t0 := tangents[3]
	var gate := Node3D.new()
	gate.position = Vector3(c0.x, elev[3], c0.y)
	gate.rotation.y = atan2(t0.x, t0.y)
	world.add_child(gate)
	var ga := StandardMaterial3D.new(); ga.albedo_color = Color(track_cfg["accent"]); ga.roughness = 0.5
	var gb := StandardMaterial3D.new(); gb.albedo_color = Color(1.0, 0.97, 0.90); gb.roughness = 0.6
	for sx in [-1.0, 1.0]:
		for k in 5:
			var seg := MeshInstance3D.new()
			var cy := CylinderMesh.new(); cy.top_radius = 0.75; cy.bottom_radius = 0.75; cy.height = 1.7
			seg.mesh = cy; seg.material_override = ga if k % 2 == 0 else gb
			seg.position = Vector3(sx * (edge + 0.9), 0.85 + k * 1.7, 0)
			gate.add_child(seg)
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3((edge + 0.9) * 2.0 + 2.4, 2.5, 0.9)
	beam.mesh = bm; beam.material_override = ga; beam.position = Vector3(0, 8.7, 0)
	gate.add_child(beam)
	var gl := Label3D.new()
	gl.text = "渦輪嘉年華"; gl.font = font_bold; gl.font_size = 150; gl.outline_size = 30; gl.pixel_size = 0.0125
	gl.outline_modulate = Color(0.28, 0.12, 0.22)
	gl.position = Vector3(0, 8.7, -0.55); gl.rotation.y = PI
	gate.add_child(gl)

	# 4. 甩尾胎痕（循環使用的小方塊）
	var sq := PlaneMesh.new(); sq.size = Vector2(0.38, 1.1)
	var skm := StandardMaterial3D.new()
	skm.albedo_color = Color(0.10, 0.07, 0.09, 0.42); skm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	xf = []
	for i in 360: xf.append(Transform3D(Basis().scaled(Vector3.ONE * 0.001), Vector3(0, -50, 0)))
	var smi := _multi(sq, skm, xf, [])
	smi.custom_aabb = AABB(Vector3(-400, -60, -400), Vector3(800, 120, 800))
	skid_mm = smi.multimesh

func build_boost_pads() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	float v = fract(UV.y * 2.6 + abs(UV.x - 0.5) * 1.5 + TIME * 2.2);
	vec3 a = vec3(1.0, 0.34, 0.06), b = vec3(1.0, 0.90, 0.22);
	vec2 e = min(UV, 1.0 - UV);
	ALBEDO = mix(vec3(1.0), mix(a, b, smoothstep(0.45, 0.55, v)), step(0.035, min(e.x, e.y * 1.6)));
}
"""
	var m := ShaderMaterial.new(); m.shader = sh
	var k := 0
	for frac in [0.105, 0.30, 0.445, 0.70, 0.84]:
		var idx := int(frac * n_pts)
		# 只放在接近直線的地方
		for off in 24:
			if abs(signed_curve((idx + off) % n_pts)) < 1.0 / 70.0:
				idx = (idx + off) % n_pts
				break
		var lat := 4.6 if k % 2 == 0 else -4.6
		k += 1
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for q in 5:
			for c in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
				var j: int = (idx + q + int(c[1])) % n_pts
				var p: Vector2 = center[j] + normals[j] * (lat + (float(c[0]) - 0.5) * 5.0)
				st.set_uv(Vector2(float(c[0]), 1.0 - (q + float(c[1])) / 5.0))
				st.add_vertex(Vector3(p.x, elev[j] + 0.05, p.y))
		var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = m
		world.add_child(mi)
		boost_pads.append({"idx": idx, "lat": lat})

func build_bridges() -> void:
	var mat_a := StandardMaterial3D.new()
	mat_a.albedo_color = track_cfg["bridge_a"]; mat_a.roughness = 0.38
	var mat_b := StandardMaterial3D.new()
	mat_b.albedo_color = track_cfg["bridge_b"]; mat_b.roughness = 0.42
	var mat_u := StandardMaterial3D.new()
	mat_u.albedo_color = track_cfg["bridge_under"]; mat_u.roughness = 0.72
	var mat_c := StandardMaterial3D.new()
	mat_c.albedo_color = track_cfg["bridge_cap"]; mat_c.roughness = 0.40

	for frac in [0.165, 0.55]:
		var idx := int(frac * n_pts)
		var c := center[idx]; var t := tangents[idx]; var y := elev[idx]
		var br := Node3D.new()
		br.position = Vector3(c.x, y, c.y)
		br.rotation.y = atan2(t.x, t.y)
		world.add_child(br)
		var span := ROAD_HALF + CURB_W + SHOULDER + 6.4
		var segs := 28
		for s_i in segs:
			var u0 := -1.0 + 2.0 * float(s_i) / float(segs)
			var u1 := -1.0 + 2.0 * float(s_i + 1) / float(segs)
			var x0 := u0 * span; var x1 := u1 * span
			var y_a0 := 9.4 * (1.0 - 0.66 * u0 * u0)
			var y_a1 := 9.4 * (1.0 - 0.66 * u1 * u1)
			var xm := 0.5 * (x0 + x1); var ym := 0.5 * (y_a0 + y_a1)
			var dx := x1 - x0; var dy := y_a1 - y_a0
			var seg_l := sqrt(dx * dx + dy * dy) + 0.12
			var ang := atan2(dy, dx)

			var deck := MeshInstance3D.new()
			var bm := BoxMesh.new(); bm.size = Vector3(seg_l, 0.92, 2.85)
			deck.mesh = bm
			deck.material_override = mat_a if s_i % 2 == 0 else mat_b
			deck.position = Vector3(xm, ym, 0); deck.rotation.z = ang
			br.add_child(deck)

			var under := MeshInstance3D.new()
			var um := BoxMesh.new(); um.size = Vector3(seg_l, 0.42, 3.05)
			under.mesh = um; under.material_override = mat_u
			under.position = Vector3(xm, ym - 0.58, 0); under.rotation.z = ang
			br.add_child(under)

			for rz in [-1.32, 1.32]:
				var rail := MeshInstance3D.new()
				var rm2 := BoxMesh.new(); rm2.size = Vector3(seg_l, 0.30, 0.30)
				rail.mesh = rm2
				rail.material_override = mat_b if s_i % 2 == 0 else mat_a
				rail.position = Vector3(xm, ym + 1.12, rz); rail.rotation.z = ang
				br.add_child(rail)
				if s_i % 2 == 0:
					var post := MeshInstance3D.new()
					var pm2 := CylinderMesh.new(); pm2.top_radius = 0.12; pm2.bottom_radius = 0.14; pm2.height = 0.85
					post.mesh = pm2; post.material_override = mat_b
					post.position = Vector3(xm, ym + 0.68, rz)
					br.add_child(post)

		for sx in [-span, span]:
			var pier := MeshInstance3D.new()
			var pm3 := CylinderMesh.new(); pm3.top_radius = 1.45; pm3.bottom_radius = 1.75; pm3.height = 4.6
			pier.mesh = pm3; pier.material_override = mat_u
			pier.position = Vector3(sx, 1.8, 0)
			br.add_child(pier)
			var cap := MeshInstance3D.new()
			var sm3 := SphereMesh.new(); sm3.radius = 1.65; sm3.height = 2.2
			cap.mesh = sm3; cap.material_override = mat_c
			cap.position = Vector3(sx, 4.3, 0)
			br.add_child(cap)

func make_sprite(t: Texture2D, height: float) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = t
	s.pixel_size = height / float(t.get_height())
	s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.centered = true
	return s

func build_props() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225 + track_cfg["id"].hash()
	var bridge_idxs := [int(0.165 * n_pts), int(0.55 * n_pts)]

	if track_cfg.get("is_candy", false):
		var single_gums := ["prop_gum_red", "prop_gum_orange", "prop_gum_purple", "prop_gum_green"]
		var town_left := [
			["prop_house_pink", 11.2], ["prop_house_purple", 10.6], ["prop_cone_pink", 16.5],
			["prop_cone_purple_blue", 16.0], ["prop_house_pink", 9.6], ["prop_tower", 13.5],
			["prop_house_purple", 10.2], ["prop_cone_purple_blue", 14.5]
		]
		var candy_right := [
			["prop_gumdrop_hill", 11.8], ["prop_lollipop", 9.8], ["prop_chocotree", 10.2],
			["prop_gumdrop_tree", 8.8], ["prop_gumdrop_hill", 9.6], ["prop_lollipop", 8.2],
			["prop_chocotree", 9.0], ["prop_cone_purple_blue", 13.0]
		]
		for side_v in [1.0, -1.0]:
			var side: float = side_v
			var i := 0
			while i < n_pts:
				var nb := false
				for bi in bridge_idxs:
					if abs(i - bi) < 4: nb = true
				if not nb:
					var dist := ROAD_HALF + CURB_W + SHOULDER + rng.randf_range(0.55, 2.35)
					var p: Vector2 = center[i] + normals[i] * side * dist
					var use_c := rng.randf() < 0.22
					var gname: String = "prop_gumdrops" if use_c else single_gums[rng.randi() % single_gums.size()]
					var h_val: float = rng.randf_range(1.6, 2.6) if use_c else rng.randf_range(1.05, 3.15)
					var s := make_sprite(tex[gname], h_val)
					s.position = Vector3(p.x, elev[i] + h_val * 0.44 - 0.12, p.y)
					if rng.randf() < 0.5: s.flip_h = true
					world.add_child(s)
					props.append({"node": s, "big": false})
				i += rng.randi_range(2, 4)
		var i := 2
		while i < n_pts - 1:
			for side_v in [1.0, -1.0]:
				var side: float = side_v
				var nb := false
				for bi in bridge_idxs:
					if abs(i - bi) < 5: nb = true
				if nb: continue
				var pool: Array = town_left if side < 0.0 else candy_right
				var kind: Array = pool[rng.randi() % pool.size()]
				var kname: String = kind[0]
				var is_big: bool = kname.begins_with("prop_house") or kname.begins_with("prop_cone") or kname == "prop_tower" or kname == "prop_gumdrop_hill"
				var dist := ROAD_HALF + CURB_W + SHOULDER + (rng.randf_range(5.2, 9.2) if is_big else rng.randf_range(3.2, 6.8))
				var j := (i + rng.randi_range(-1, 1) + n_pts) % n_pts
				var p: Vector2 = center[j] + normals[j] * side * dist
				if p.distance_to(center[nearest_index(p, j)]) < ROAD_HALF + CURB_W + SHOULDER + 2.6: continue
				var h_val: float = kind[1] * rng.randf_range(0.88, 1.18)
				var s := make_sprite(tex[kname], h_val)
				s.position = Vector3(p.x, elev[j] + h_val * 0.47 - 0.25, p.y)
				if rng.randf() < 0.5: s.flip_h = true
				world.add_child(s)
				props.append({"node": s, "big": is_big})
			i += 4
		var far_left := ["prop_cone_pink", "prop_cone_purple_blue", "prop_house_purple", "prop_house_pink", "prop_tower"]
		var far_right := ["prop_gumdrop_hill", "prop_cone_purple_blue", "prop_chocotree", "prop_lollipop", "prop_cone_pink", "prop_gumdrop_tree"]
		for k in 76:
			var j := int(float(k) / 76.0 * n_pts) % n_pts
			var side := -1.0 if k % 2 == 0 else 1.0
			var fpool: Array = far_left if side < 0.0 else far_right
			var kname: String = fpool[k % fpool.size()]
			var dist := rng.randf_range(20.5, 46.0)
			var p: Vector2 = center[j] + normals[j] * side * dist
			if p.distance_to(center[nearest_index(p)]) < ROAD_HALF + 14.0: continue
			var h_val := rng.randf_range(14.5, 22.0)
			var s := make_sprite(tex[kname], h_val)
			s.position = Vector3(p.x, max(0.0, elev[j] - 0.5) + h_val * 0.47 - 0.3, p.y)
			if rng.randf() < 0.5: s.flip_h = true
			world.add_child(s)
			props.append({"node": s, "big": true})
	else:
		var tprops: Array = track_cfg.get("props", [])
		if tprops.is_empty():
			return
		# Layer 1: Smaller foreground accent props close to curb
		var accent_entry: Array = tprops[tprops.size() - 1]
		for side_v in [1.0, -1.0]:
			var side: float = side_v
			var i := 0
			while i < n_pts:
				var nb := false
				for bi in bridge_idxs:
					if abs(i - bi) < 4: nb = true
				if not nb:
					var dist := ROAD_HALF + CURB_W + SHOULDER + rng.randf_range(1.2, 3.0)
					var p: Vector2 = center[i] + normals[i] * side * dist
					if p.distance_to(center[nearest_index(p, i)]) >= ROAD_HALF + CURB_W + SHOULDER + 0.8:
						var pe: Array = accent_entry if rng.randf() < 0.6 else tprops[rng.randi() % tprops.size()]
						var h_val: float = float(pe[1]) * rng.randf_range(0.45, 0.72)
						var s := make_sprite(tex[pe[0]], h_val)
						s.position = Vector3(p.x, elev[i] + h_val * 0.45 - 0.15, p.y)
						if rng.randf() < 0.5: s.flip_h = true
						world.add_child(s)
						props.append({"node": s, "big": false})
				i += rng.randi_range(3, 5)
		# Layer 2: Signature roadside clay landmarks on both sides
		var i := 2
		while i < n_pts - 1:
			for side_v in [1.0, -1.0]:
				var side: float = side_v
				var nb := false
				for bi in bridge_idxs:
					if abs(i - bi) < 5: nb = true
				if nb: continue
				var pe: Array = tprops[rng.randi() % tprops.size()]
				var dist := ROAD_HALF + CURB_W + SHOULDER + rng.randf_range(4.8, 9.6)
				var j := (i + rng.randi_range(-1, 1) + n_pts) % n_pts
				var p: Vector2 = center[j] + normals[j] * side * dist
				if p.distance_to(center[nearest_index(p, j)]) < ROAD_HALF + CURB_W + SHOULDER + 2.8: continue
				var h_val: float = float(pe[1]) * rng.randf_range(0.85, 1.18)
				var s := make_sprite(tex[pe[0]], h_val)
				s.position = Vector3(p.x, elev[j] + h_val * 0.47 - 0.25, p.y)
				if rng.randf() < 0.5: s.flip_h = true
				world.add_child(s)
				props.append({"node": s, "big": true})
			i += 4
		# Layer 3: Mid-distant towering skyline landmarks
		for k in 72:
			var j := int(float(k) / 72.0 * n_pts) % n_pts
			var side := -1.0 if k % 2 == 0 else 1.0
			var pe: Array = tprops[k % tprops.size()]
			var dist := rng.randf_range(20.5, 46.0)
			var p: Vector2 = center[j] + normals[j] * side * dist
			if p.distance_to(center[nearest_index(p)]) < ROAD_HALF + 14.0: continue
			var h_val: float = float(pe[1]) * rng.randf_range(1.25, 1.75)
			var s := make_sprite(tex[pe[0]], h_val)
			s.position = Vector3(p.x, max(0.0, elev[j] - 0.5) + h_val * 0.47 - 0.3, p.y)
			if rng.randf() < 0.5: s.flip_h = true
			world.add_child(s)
			props.append({"node": s, "big": true})

func hide_near_camera() -> void:
	var cp := cam.global_position
	var fwd := -cam.global_transform.basis.z
	for pr in props:
		var n: Sprite3D = pr["node"]
		var rel := n.global_position - cp
		var dist := rel.length()
		var ahead := rel.dot(fwd)
		var min_d := 8.5 if pr["big"] else 4.2
		n.visible = not (ahead > -1.0 and dist < min_d) and ahead > -12.0 and (pr["big"] or dist < 130.0)

func build_items() -> void:
	var outer_mesh := BoxMesh.new(); outer_mesh.size = Vector3(1.38, 1.38, 1.38)
	var outer_mat := StandardMaterial3D.new()
	outer_mat.albedo_texture = tex["item_box_face"]
	outer_mat.uv1_scale = Vector3(3.0, 2.0, 1.0)
	outer_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.92)
	outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outer_mat.metallic = 0.08; outer_mat.roughness = 0.14
	outer_mat.emission_enabled = true
	outer_mat.emission_texture = tex["item_box_face"]
	outer_mat.emission = Color(1.0, 0.95, 0.82)
	outer_mat.emission_energy_multiplier = 0.32

	var core_mesh := BoxMesh.new(); core_mesh.size = Vector3(0.76, 0.76, 0.76)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(1.0, 0.78, 0.10, 0.36)
	core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	core_mat.emission_enabled = true
	core_mat.emission = Color(1.0, 0.78, 0.12)
	core_mat.emission_energy_multiplier = 0.35

	for frac in [0.07, 0.14, 0.25, 0.38, 0.51, 0.64, 0.78, 0.90]:
		var base_idx := int(frac * n_pts) % n_pts
		var y := elev[base_idx]
		for lat in [-6.8, -3.4, 0.0, 3.4, 6.8]:
			var p: Vector2 = center[base_idx] + normals[base_idx] * lat
			var holder := Node3D.new()
			holder.position = Vector3(p.x, y + 2.15, p.y)
			holder.rotation = Vector3(0.18, randf() * TAU, 0.14)
			var outer := MeshInstance3D.new(); outer.mesh = outer_mesh; outer.material_override = outer_mat
			holder.add_child(outer)
			var core := MeshInstance3D.new(); core.mesh = core_mesh; core.material_override = core_mat
			core.rotation = Vector3(0.4, 0.5, 0.3)
			holder.add_child(core)
			world.add_child(holder)
			item_boxes.append({"node": holder, "pos": p, "base_y": y + 2.15, "active": true, "timer": 0.0, "phase": randf() * TAU})

func make_kart(rname: String) -> Dictionary:
	var root := Node3D.new()
	world.add_child(root)
	var sh := MeshInstance3D.new()
	var q := QuadMesh.new(); q.size = Vector2(4.7, 3.4)
	sh.mesh = q
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = tex["blob_shadow"]
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sh.material_override = sm
	sh.rotation_degrees = Vector3(-90, 0, 0)
	sh.position = Vector3(0, 0.04, 0)
	root.add_child(sh)

	var rear := _kart_tex("kart_" + rname + "_rear")
	# 以車寬為準，八台車看起來才一樣大
	var h: float = clamp(3.45 * rear["ratio"], 3.3, 4.25)
	var s := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE * 1.32
	qm.center_offset = Vector3(0, 0.5, 0)
	s.mesh = qm
	var kmat := ShaderMaterial.new()
	kmat.shader = KART_SHADER
	kmat.set_shader_parameter("wheel_top", WHEEL_TOP.get(rname, 0.72))
	s.material_override = kmat
	s.extra_cull_margin = 3.0
	root.add_child(s)

	# 跟著車頭方向轉的特效：排氣火焰、甩尾火花
	var rig := Node3D.new()
	root.add_child(rig)
	var flames := []
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(1.0, 0.50, 0.10, 0.88); fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for fx in [-0.52, 0.52]:
		var fl := MeshInstance3D.new()
		var cone := CylinderMesh.new(); cone.top_radius = 0.0; cone.bottom_radius = 0.17; cone.height = 0.95; cone.radial_segments = 10
		fl.mesh = cone; fl.material_override = fm
		fl.position = Vector3(fx, 0.55, -1.0); fl.rotation.x = -PI / 2.0 + 0.10
		fl.visible = false
		rig.add_child(fl); flames.append(fl)
	var sparks := []
	for fx in [-1.35, 1.35]:
		var cp := CPUParticles3D.new()
		var sq := QuadMesh.new(); sq.size = Vector2(0.13, 0.34)
		var spm := StandardMaterial3D.new()
		spm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; spm.vertex_color_use_as_albedo = true
		spm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; spm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		spm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sq.material = spm
		cp.mesh = sq; cp.amount = 16; cp.lifetime = 0.32; cp.local_coords = false; cp.emitting = false
		cp.direction = Vector3(signf(fx) * 0.6, 0.9, -1.0); cp.spread = 24.0
		cp.initial_velocity_min = 5.0; cp.initial_velocity_max = 9.0; cp.gravity = Vector3(0, -16, 0)
		cp.scale_amount_min = 0.6; cp.scale_amount_max = 1.4
		cp.position = Vector3(fx, 0.18, -0.9)
		rig.add_child(cp); sparks.append(cp)

	# Bubble shield mesh (hidden until active)
	var bubble := MeshInstance3D.new()
	var bsm := SphereMesh.new(); bsm.radius = 2.5; bsm.height = 4.8
	bubble.mesh = bsm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.45, 0.90, 1.0, 0.36)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.emission_enabled = true; bmat.emission = Color(0.4, 0.88, 1.0); bmat.emission_energy_multiplier = 0.65
	bubble.material_override = bmat
	bubble.position = Vector3(0, 1.9, 0)
	bubble.visible = false
	root.add_child(bubble)

	# Star golden aura mesh (hidden until active)
	var aura := MeshInstance3D.new()
	var asm := TorusMesh.new(); asm.inner_radius = 1.45; asm.outer_radius = 1.62
	aura.mesh = asm
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(1.0, 0.86, 0.16, 0.82)
	amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	amat.emission_enabled = true; amat.emission = Color(1.0, 0.84, 0.15); amat.emission_energy_multiplier = 1.4
	aura.material_override = amat
	aura.position = Vector3(0, 0.45, 0)
	aura.visible = false
	root.add_child(aura)

	var views := []
	if tex.has("kart_" + rname + "_v4"):
		views.append(rear)
		for v in range(1, 5):
			views.append(_kart_tex("kart_%s_v%d" % [rname, v]))
	return {"root": root, "sprite": s, "mat": kmat, "rear": rear, "views": views, "view": 0, "drift_tex": _kart_tex("kart_fox_drift") if rname == "fox" else {}, "rig": rig, "flames": flames, "sparks": sparks, "shadow": sh, "bubble": bubble, "aura": aura, "h": h}

# 取得車手圖與去除透明邊後的範圍
func _kart_tex(key: String) -> Dictionary:
	var t: Texture2D = tex[key]
	var full := Vector2(t.get_width(), t.get_height())
	var u: Rect2 = KART_RECTS.get(key, Rect2(Vector2.ZERO, full))
	return {"tex": t, "rect": Vector4(u.position.x / full.x, u.position.y / full.y, u.size.x / full.x, u.size.y / full.y), "ratio": u.size.y / u.size.x, "px": u.size}

func build_racers() -> void:
	racers.clear()
	var order: Array[String] = []
	var player_id: String = GameData.selected_racer
	if GameData.mode == "time_trial":
		order = [player_id]
	else:
		# Place 7 rivals ahead, player at 8th (or matching online slot)
		for rc in GameData.RACERS:
			if rc["id"] != player_id:
				order.append(rc["id"])
		order.append(player_id)
		if online and NetworkManager.race_order.size() == 8:
			# 連線：所有手機使用房主決定的同一份起跑順序
			order.clear()
			for id_v in NetworkManager.race_order:
				order.append(str(id_v))

	var base_skill: float = float(diff_cfg.get("ai_skill", 0.96))
	var grid_offsets := [
		[38.0, -3.6], [33.0, 3.6], [28.0, -3.6], [23.0, 3.6],
		[18.0, -3.6], [13.0, 3.6], [8.0, -3.6], [3.0, 3.6],
	]
	if GameData.mode == "time_trial":
		grid_offsets = [[2.5, 0.0]]

	for i in order.size():
		var rid: String = order[i]
		var rcfg := GameData.get_racer(rid)
		var is_pl := (rid == player_id)
		var off: Array = grid_offsets[i]
		var idx := int(off[0] / (track_len / float(n_pts))) % n_pts
		var lat: float = float(off[1])
		var p: Vector2 = center[idx] + normals[idx] * lat
		var t: Vector2 = tangents[idx]
		var ang := atan2(t.x, t.y)
		var kart := make_kart(rid)
		var y := height_at(p, idx)
		kart["root"].position = Vector3(p.x, y, p.y)
		var sk: float = base_skill * (0.94 + 0.02 * float(i))
		var r := {
			"id": rid,
			"name": rcfg["name"],
			"cfg": rcfg,
			"is_player": is_pl,
			"is_human": is_pl or (online and NetworkManager.slot_of_racer(rid) >= 0),
			"ctl": "local" if is_pl else "ai",
			"net_name": "",
			"debt": 0,
			"slot": i,
			"kart": kart,
			"pos": p,
			"heading": ang,
			"vel_ang": ang,
			"speed": 0.0,
			"idx": idx,
			"last_idx": idx,
			"lap": 1,
			"prog": float(idx) / float(n_pts),
			"drift": false,
			"drift_dir": 0.0,
			"charge": 0.0,
			"boost": 0.0,
			"boost_power": 1.0,
			"spin_timer": 0.0,
			"shield_timer": 0.0,
			"star_timer": 0.0,
			"smoke_slow": 0.0,
			"item": "" if GameData.mode != "time_trial" else "star",
			"tt_boosts": 3 if GameData.mode == "time_trial" else 0,
			"roulette_timer": 0.0,
			"ai_use_cd": randf_range(1.5, 4.0),
			"puff_t": 0.0,
			"ai_lat": randf_range(-4.8, 4.8),
			"steer_s": 0.0, "wall_cd": 0.0, "pad_cd": 0.0, "drift_wait": 0.0,
			"spin": 0.0, "lean": 0.0, "roll": 0.0, "yaw": 0.0, "hop": 0.0, "squash": 0.0, "squash_v": 0.0,
			"prev_head": ang, "prev_drift": false, "skid_d": 0.0, "ph": randf() * TAU,
			"ai_skill": sk,
			"finished": false,
			"finish_time": 0.0,
		}
		if online:
			if not is_pl and (r["is_human"] or not NetworkManager.is_host):
				r["ctl"] = "remote"
			if r["is_human"]:
				r["net_name"] = NetworkManager.human_players[NetworkManager.slot_of_racer(rid)]["name"]
				if not is_pl:
					add_name_tag(r)
		racers.append(r)
		if is_pl:
			player = r

func add_name_tag(r: Dictionary) -> void:
	var tag := Label3D.new()
	tag.text = r["net_name"]
	tag.font = font_bold
	tag.font_size = 72
	tag.outline_size = 20
	tag.pixel_size = 0.0085
	tag.modulate = Color(1.0, 0.92, 0.42)
	tag.outline_modulate = Color(0.24, 0.12, 0.20)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, 4.7, 0)
	r["kart"]["root"].add_child(tag)
	r["kart"]["tag"] = tag

func wrap_angle(a: float) -> float:
	return atan2(sin(a), cos(a))

func player_input() -> Array:
	var steer := 0.0
	if key_left or touch_ids.values().has("left"): steer += 1.0
	if key_right or touch_ids.values().has("right"): steer -= 1.0
	var gas: bool = key_gas or touch_ids.values().has("gas")
	var drift: bool = key_drift or touch_ids.values().has("drift")
	var brake: bool = key_brake or touch_ids.values().has("brake")
	var rev: bool = key_reverse or touch_ids.values().has("reverse")
	if key_brake and float(player["speed"]) <= 0.1:
		rev = true # 鍵盤：煞停後繼續按住就倒車
	var use_it: bool = item_just_pressed
	item_just_pressed = false
	if autopilot:
		var ai_c := ai_control(player, 0.016)
		if force_drift:
			return [force_drift_dir, true, true, false, false]
		return [ai_c[0], true, ai_c[2], ai_c[3], false]
	return [steer, gas, drift, use_it, brake, rev]

func ai_control(r: Dictionary, dt: float) -> Array:
	var look := (int(r["idx"]) + 14) % n_pts
	var target: Vector2 = center[look] + normals[look] * float(r["ai_lat"])
	var to := target - Vector2(r["pos"])
	var want := atan2(to.x, to.y)
	var diff := wrap_angle(want - float(r["heading"]))
	var steer: float = clamp(diff * 2.2, -1.0, 1.0)
	var drift: bool = abs(diff) > 0.40 and float(r["speed"]) > 22.0
	var use_it := false
	if str(r["item"]) != "" and float(r["roulette_timer"]) <= 0.0:
		r["ai_use_cd"] = float(r["ai_use_cd"]) - dt
		if float(r["ai_use_cd"]) <= 0.0:
			use_it = true
			r["ai_use_cd"] = randf_range(2.0, 5.0)
	return [steer, true, drift, use_it]

func show_banner(txt: String, col := Color(1.0, 0.92, 0.25), dur := 1.8) -> void:
	banner_text = txt
	banner_color = col
	banner_timer = dur

func use_item(r: Dictionary) -> void:
	if GameData.mode == "time_trial":
		if int(r["tt_boosts"]) > 0:
			r["tt_boosts"] = int(r["tt_boosts"]) - 1
			r["boost"] = max(float(r["boost"]), 1.6)
			r["boost_power"] = 1.28
			if r["is_player"]:
				AudioManager.play_sfx("sfx_boost")
				show_banner("渦輪衝刺！剩餘 %d 次" % int(r["tt_boosts"]), Color(0.35, 0.92, 1.0), 1.3)
		return

	var it: String = str(r["item"])
	if it == "" or float(r["roulette_timer"]) > 0.0:
		return
	r["item"] = ""
	if r["is_player"]:
		AudioManager.play_sfx("sfx_item_use")
		show_banner("使用 %s！" % GameData.ITEMS[it]["name"], GameData.ITEMS[it]["color"], 1.35)
	if online:
		NetworkManager.send_item({"id": r["id"], "item": it, "x": snapped(r["pos"].x, 0.01), "z": snapped(r["pos"].y, 0.01), "h": snapped(float(r["heading"]), 0.001)})
	fire_item(r, it)

# 道具的實際效果；連線時每支手機都會執行，命中只由「負責那台車」的手機判定
func fire_item(r: Dictionary, it: String) -> void:
	match it:
		"jelly":
			# Launch bouncing polka-dot jelly ball forward
			var fwd := Vector2(sin(float(r["heading"])), cos(float(r["heading"])))
			var pos: Vector2 = Vector2(r["pos"]) + fwd * 3.0
			var node := MeshInstance3D.new()
			var sm := SphereMesh.new(); sm.radius = 0.85; sm.height = 1.7
			node.mesh = sm
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.28, 0.88, 0.38)
			mat.emission_enabled = true; mat.emission = Color(0.95, 0.32, 0.68); mat.emission_energy_multiplier = 0.35
			node.material_override = mat
			var y := height_at(pos, int(r["idx"]))
			node.position = Vector3(pos.x, y + 0.9, pos.y)
			world.add_child(node)
			projectiles.append({"node": node, "pos": pos, "dir": fwd, "speed": 58.0, "owner": r["id"], "life": 4.2, "idx": int(r["idx"]), "phase": 0.0})
		"shield":
			r["shield_timer"] = 7.5
		"star":
			r["star_timer"] = 6.0
			r["boost"] = max(float(r["boost"]), 6.0)
			r["boost_power"] = 1.28
			if r["is_player"]:
				AudioManager.play_sfx("sfx_boost", 1.15)
		"top":
			# Spin out all rivals within 12.5m + expanding visual ring
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new(); tm.inner_radius = 1.0; tm.outer_radius = 1.6
			ring.mesh = tm
			var rmat := StandardMaterial3D.new()
			rmat.albedo_color = Color(1.0, 0.35, 0.25, 0.85)
			rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			rmat.emission_enabled = true; rmat.emission = Color(1.0, 0.5, 0.2); rmat.emission_energy_multiplier = 1.2
			ring.material_override = rmat
			var y := height_at(r["pos"], int(r["idx"]))
			ring.position = Vector3(r["pos"].x, y + 0.8, r["pos"].y)
			world.add_child(ring)
			projectiles.append({"node": ring, "pos": Vector2(r["pos"]), "dir": Vector2.ZERO, "speed": 0.0, "owner": r["id"], "life": 0.55, "idx": int(r["idx"]), "phase": 0.0, "kind": "top_ring"})
			for other in racers:
				if other["id"] == r["id"]: continue
				if Vector2(other["pos"]).distance_to(Vector2(r["pos"])) < 13.0:
					hit_racer(other)
		"smoke":
			# Drop thick smoke cloud cluster behind kart
			var back := -Vector2(sin(float(r["heading"])), cos(float(r["heading"])))
			var spos: Vector2 = Vector2(r["pos"]) + back * 3.8
			var y := height_at(spos, int(r["idx"]))
			var nodes := []
			for k in 6:
				var sp := make_sprite(tex["puff_cloud"], randf_range(3.2, 4.8))
				sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
				sp.modulate = Color(0.76, 0.66, 0.88, 0.88)
				var off := Vector2(randf_range(-2.2, 2.2), randf_range(-2.2, 2.2))
				sp.position = Vector3(spos.x + off.x, y + randf_range(1.2, 2.4), spos.y + off.y)
				world.add_child(sp)
				nodes.append(sp)
			smoke_hazards.append({"nodes": nodes, "pos": spos, "life": 7.5, "owner": r["id"]})

func hit_racer(r: Dictionary) -> void:
	if r["ctl"] == "remote":
		return
	if float(r["star_timer"]) > 0.0:
		return
	if float(r["shield_timer"]) > 0.0:
		r["shield_timer"] = 0.0
		if r["is_player"]:
			show_banner("泡泡護盾擋下攻擊！", Color(0.45, 0.92, 1.0), 1.3)
		return
	r["spin_timer"] = 1.15
	r["speed"] = float(r["speed"]) * 0.35
	if r["is_player"]:
		AudioManager.play_sfx("sfx_hit")
		show_banner("打滑了！", Color(1.0, 0.42, 0.38), 1.1)

func update_racer(r: Dictionary, ctrl: Array, dt: float) -> void:
	var steer: float = float(ctrl[0])
	var gas: bool = bool(ctrl[1])
	var drift_btn: bool = bool(ctrl[2])
	var use_it: bool = bool(ctrl[3])
	var brake: bool = bool(ctrl[4]) if ctrl.size() > 4 else false
	var rev: bool = bool(ctrl[5]) if ctrl.size() > 5 else false
	# 按鍵轉向改為漸進：輕點微調、按住才打滿
	var rate := 5.0 if abs(steer) > 0.05 else 8.0
	if steer * float(r["steer_s"]) < 0.0:
		rate = 11.0
	r["steer_s"] = move_toward(float(r["steer_s"]), steer, rate * dt)
	if r["is_player"]:
		steer = float(r["steer_s"])
	r["wall_cd"] = max(0.0, float(r["wall_cd"]) - dt)
	r["pad_cd"] = max(0.0, float(r["pad_cd"]) - dt)

	if float(r["roulette_timer"]) > 0.0:
		r["roulette_timer"] = max(0.0, float(r["roulette_timer"]) - dt)
	if float(r["shield_timer"]) > 0.0:
		r["shield_timer"] = max(0.0, float(r["shield_timer"]) - dt)
	if float(r["star_timer"]) > 0.0:
		r["star_timer"] = max(0.0, float(r["star_timer"]) - dt)
	if float(r["smoke_slow"]) > 0.0:
		r["smoke_slow"] = max(0.0, float(r["smoke_slow"]) - dt)

	if started and use_it and not r["finished"]:
		use_item(r)

	var rcfg: Dictionary = r["cfg"]
	var diff_mul: float = float(diff_cfg.get("speed_mul", 1.0))
	var max_spd: float = BASE_SPEED * diff_mul * float(rcfg["spd_mul"])
	if not r["is_player"]:
		max_spd *= float(r["ai_skill"])
		# Gentle rubber-banding so races stay exciting
		var p_prog := lead_human_progress()
		var r_prog := raw_progress(r)
		var gap := p_prog - r_prog
		max_spd *= clamp(1.0 + gap * 0.14, 0.88, 1.14)

	if float(r["boost"]) > 0.0:
		r["boost"] = max(0.0, float(r["boost"]) - dt)
		max_spd *= float(r.get("boost_power", 1.22))
	if float(r["smoke_slow"]) > 0.0:
		max_spd *= 0.62
	var lat_now := lateral_of(r["pos"], int(r["idx"]))
	if abs(lat_now) > ROAD_HALF + CURB_W and float(r["star_timer"]) <= 0.0:
		max_spd *= 0.74 # 壓到路肩只會變慢，不會卡住

	if not started:
		r["speed"] = 0.0
	elif float(r["spin_timer"]) > 0.0:
		r["spin_timer"] = max(0.0, float(r["spin_timer"]) - dt)
		r["speed"] = move_toward(float(r["speed"]), 0.0, 18.0 * dt)
	else:
		var accel: float = 24.0 * float(rcfg["acc_mul"]) * (1.35 if float(r["boost"]) > 0.0 else 1.0)
		var sp0 := float(r["speed"])
		if rev and not gas:
			# 倒車：前進中先煞停，再往後退
			r["speed"] = max(0.0, sp0 - BRAKE_DECEL * dt) if sp0 > 0.0 else max(-REVERSE_SPEED, sp0 - 20.0 * dt)
		elif brake:
			# 煞車優先於加速
			r["speed"] = move_toward(sp0, 0.0, BRAKE_DECEL * dt)
		elif gas:
			if sp0 < 0.0:
				r["speed"] = min(0.0, sp0 + BRAKE_DECEL * dt)
			elif sp0 > max_spd:
				r["speed"] = max(max_spd, sp0 - 20.0 * dt)
			else:
				r["speed"] = min(max_spd, sp0 + accel * dt)
		else:
			r["speed"] = move_toward(sp0, 0.0, 16.0 * dt)

	var spd: float = float(r["speed"])
	var hdl: float = float(rcfg["hdl_mul"])
	if started and float(r["spin_timer"]) <= 0.0:
		# 要有轉向才會開始甩尾（只按漂移鍵不會突然往左滑）
		if drift_btn and spd > 16.0 and (r["drift"] or abs(steer) > 0.1):
			if not r["drift"]:
				r["drift"] = true
				r["drift_dir"] = sign(steer)
				r["charge"] = 0.0
			r["charge"] = min(2.6, float(r["charge"]) + dt)
			var turn: float = (float(r["drift_dir"]) * 1.0 + steer * 0.70) * 1.42 * hdl * _stable(r, float(r["drift_dir"]), 0.75)
			r["heading"] = wrap_angle(float(r["heading"]) + turn * dt)
			r["vel_ang"] = lerp_angle(float(r["vel_ang"]), float(r["heading"]) - float(r["drift_dir"]) * 0.24, min(1.0, 6.0 * dt))
		else:
			if r["drift"]:
				var ch: float = float(r["charge"])
				if ch > 0.45:
					if ch >= 1.8:
						r["boost"] = max(float(r["boost"]), 1.65); r["boost_power"] = 1.28
					elif ch >= 1.0:
						r["boost"] = max(float(r["boost"]), 1.15); r["boost_power"] = 1.22
					else:
						r["boost"] = max(float(r["boost"]), 0.70); r["boost_power"] = 1.16
					if r["is_player"]:
						AudioManager.play_sfx("sfx_boost", 1.0 + clamp(ch * 0.12, 0.0, 0.25))
				r["drift"] = false
				r["charge"] = 0.0
			var turn: float = steer * 1.80 * hdl * clamp(abs(spd) / 12.0, 0.0, 1.0) * (-1.0 if spd < 0.0 else _stable(r, steer, 0.38))
			r["heading"] = wrap_angle(float(r["heading"]) + turn * dt)
			r["vel_ang"] = lerp_angle(float(r["vel_ang"]), float(r["heading"]), min(1.0, 9.0 * dt))

		if r["is_player"] and spd > 6.0:
			steer_assist(r, float(ctrl[0]), lat_now, dt)

	var dir := Vector2(sin(float(r["vel_ang"])), cos(float(r["vel_ang"])))
	r["pos"] = Vector2(r["pos"]) + dir * spd * dt

	var ni := nearest_index(r["pos"], int(r["idx"]))
	var lat := lateral_of(r["pos"], ni)
	var limit := ROAD_HALF + CURB_W + SHOULDER - 1.6
	if abs(lat) > limit:
		# 護欄：貼著滑過去並把車頭導回賽道，不再每格狂扣速度
		r["pos"] = Vector2(r["pos"]) - normals[ni] * (lat - sign(lat) * limit)
		var ta := atan2(tangents[ni].x, tangents[ni].y)
		var off := wrap_angle(float(r["vel_ang"]) - ta)
		if abs(off) > PI / 2.0:
			ta = wrap_angle(ta + PI)
			off = wrap_angle(float(r["vel_ang"]) - ta)
		var impact: float = abs(sin(off))
		if float(r["wall_cd"]) <= 0.0 and impact > 0.12:
			r["wall_cd"] = 0.5
			r["speed"] = float(r["speed"]) * (1.0 - 0.32 * impact)
			if r["is_player"]:
				cam_shake = max(cam_shake, 0.25 + impact * 0.5)
				AudioManager.play_sfx("sfx_hit", 1.5)
		if float(r["speed"]) > 0.0:
			r["heading"] = lerp_angle(float(r["heading"]), ta, min(1.0, 5.0 * dt))
			r["vel_ang"] = lerp_angle(float(r["vel_ang"]), ta, min(1.0, 12.0 * dt))
	# 加速踏板
	if float(r["pad_cd"]) <= 0.0 and started and float(r["speed"]) > 3.0:
		for pad in boost_pads:
			var di: int = (ni - int(pad["idx"]) + n_pts) % n_pts
			if di <= 5 and abs(lat - float(pad["lat"])) < 3.0:
				r["pad_cd"] = 1.2
				r["boost"] = max(float(r["boost"]), 1.0)
				r["boost_power"] = 1.30
				r["speed"] = max(float(r["speed"]), BASE_SPEED * diff_mul)
				if r["is_player"]:
					AudioManager.play_sfx("sfx_boost", 1.1)
				break

	# Lap crossing detection
	var prev_i: int = int(r["last_idx"])
	if prev_i < int(n_pts * 0.20) and ni > int(n_pts * 0.80):
		# 倒退越過起跑線：記一筆，下次前進越線只抵銷、不算新的一圈
		r["debt"] = int(r["debt"]) + 1
	elif prev_i > int(n_pts * 0.80) and ni < int(n_pts * 0.20) and int(r["debt"]) > 0:
		r["debt"] = int(r["debt"]) - 1
	elif prev_i > int(n_pts * 0.80) and ni < int(n_pts * 0.20):
		r["lap"] = int(r["lap"]) + 1
		if r["is_player"]:
			if int(r["lap"]) == GameData.LAPS:
				AudioManager.play_sfx("sfx_lap")
				AudioManager.bgm_player.pitch_scale = 1.09 # 最後一圈音樂加快
				show_banner("最後一圈！衝啊！", Color(1.0, 0.78, 0.22), 2.0)
			elif int(r["lap"]) <= GameData.LAPS:
				AudioManager.play_sfx("sfx_lap")
				show_banner("第 %d / %d 圈" % [int(r["lap"]), GameData.LAPS], Color(0.55, 0.95, 1.0), 1.4)
		if int(r["lap"]) > GameData.LAPS and not r["finished"]:
			r["finished"] = true
			r["finish_time"] = race_time
			if r["is_player"]:
				finished = true
				finish_delay = 2.2
				AudioManager.play_sfx("sfx_finish")
				show_banner("衝線！第 %d 名！" % rank_of(r), Color(1.0, 0.88, 0.22), 2.5)
	r["last_idx"] = ni
	r["idx"] = ni
	r["prog"] = float(ni) / float(n_pts)

	update_visual(r, dt)

# 穩定輔助：車頭已經偏離賽道方向很多、還繼續往同一邊打時，減弱轉向；往回修正時加強
# 避免左右過度修正造成蛇行撞牆（逆向或想掉頭時不干涉）
func _stable(r: Dictionary, steer: float, free: float) -> float:
	if not r["is_player"] or abs(steer) < 0.05:
		return 1.0
	var j: int = (int(r["idx"]) + 6) % n_pts
	var e := wrap_angle(float(r["heading"]) - atan2(tangents[j].x, tangents[j].y))
	if abs(e) > 1.5:
		return 1.0
	if e * steer > 0.0:
		return clamp(1.0 - (abs(e) - free) / 0.40, 0.12, 1.0)
	return 1.0 + min(0.35, abs(e) * 0.6)

# 駕駛輔助：放開方向時車頭慢慢順著賽道；快壓出路面時往內拉一點
func steer_assist(r: Dictionary, raw: float, lat: float, dt: float) -> void:
	if r["drift"]:
		return
	var j: int = (int(r["idx"]) + 5) % n_pts
	var err := wrap_angle(atan2(tangents[j].x, tangents[j].y) - float(r["heading"]))
	if abs(err) > 1.2:
		return # 逆向或掉頭時不干涉
	if abs(raw) < 0.05:
		r["heading"] = wrap_angle(float(r["heading"]) + clamp(err * 1.5, -0.75, 0.75) * dt)
	var danger: float = clamp((abs(lat) - ROAD_HALF * 0.62) / (ROAD_HALF * 0.38), 0.0, 1.0)
	if danger > 0.0:
		var inward: Vector2 = -normals[int(r["idx"])] * sign(lat)
		var fwd := Vector2(sin(float(r["heading"])), cos(float(r["heading"])))
		if fwd.dot(inward) < 0.10:
			var turn: float = sign(wrap_angle(atan2(inward.x, inward.y) - float(r["heading"])))
			r["heading"] = wrap_angle(float(r["heading"]) + turn * danger * 1.05 * dt)

func _spring(r: Dictionary, dt: float) -> void:
	r["squash_v"] = float(r["squash_v"]) + (-float(r["squash"]) * 260.0 - float(r["squash_v"]) * 16.0) * dt
	r["squash"] = clamp(float(r["squash"]) + float(r["squash_v"]) * dt, -0.16, 0.2)

# 依「車頭方向」與「鏡頭看過去的方向」的夾角挑選角度：0 背面、1 斜後、2 側面、3 斜前、4 正面
func _pick_view(r: Dictionary, dd: float, t01: float) -> void:
	var kart: Dictionary = r["kart"]
	var see := Vector2(r["pos"].x - cam_pos.x, r["pos"].y - cam_pos.z)
	var rel := wrap_angle(float(r["heading"]) - atan2(see.x, see.y))
	rel += dd * 0.42 + t01 * 0.10
	if float(r["spin_timer"]) > 0.0:
		# 被打中：原地轉兩圈
		rel += (1.0 - float(r["spin_timer"]) / 1.15) * TAU * 2.0
	rel = wrap_angle(rel)
	var a: float = abs(rel)
	var limits := [0.36, 1.13, 2.01, 2.79]
	var cur: int = kart["view"]
	var want := 0
	for i in 4:
		# 切換點留一點緩衝，避免在臨界角度閃來閃去
		if a > float(limits[i]) + (-0.06 if cur > i else 0.06):
			want = i + 1
	kart["view"] = want
	kart["view_left"] = rel > 0.0

func animate_kart(r: Dictionary, dt: float) -> void:
	var kart: Dictionary = r["kart"]
	var spd := float(r["speed"])
	var v01: float = clamp(abs(spd) / BASE_SPEED, 0.0, 1.4)
	var turn: float = wrap_angle(float(r["heading"]) - float(r["prev_head"])) / max(dt, 0.001)
	r["prev_head"] = r["heading"]
	var dd: float = float(r["drift_dir"]) if r["drift"] else 0.0
	# 甩尾起步小跳
	if r["drift"] and not r["prev_drift"]:
		r["hop"] = 0.24
	r["prev_drift"] = r["drift"]
	var hop_y := 0.0
	if float(r["hop"]) > 0.0:
		r["hop"] = max(0.0, float(r["hop"]) - dt)
		hop_y = sin(float(r["hop"]) / 0.24 * PI) * 0.55
		if float(r["hop"]) <= 0.0:
			r["squash_v"] = 3.2
	_spring(r, dt)
	# 正值＝左轉；車身往彎內傾、車手被甩向彎外
	var t01: float = clamp(turn / 1.8, -1.0, 1.0) * min(1.0, v01 * 1.5)
	r["lean"] = lerp(float(r["lean"]), t01 * 0.075 + dd * 0.05, min(1.0, 9.0 * dt))
	r["roll"] = lerp(float(r["roll"]), t01 * 0.045 + dd * 0.06, min(1.0, 10.0 * dt))
	r["yaw"] = lerp(float(r["yaw"]), t01 * 0.28 + dd * 0.38, min(1.0, 9.0 * dt))
	r["spin"] = fmod(float(r["spin"]) + spd * 1.45 * dt, TAU)
	var ph := race_time * (13.0 + 12.0 * v01) + float(r["ph"])
	var rough := 2.4 if abs(lateral_of(r["pos"], int(r["idx"]))) > ROAD_HALF - 0.3 else 1.0
	var idle := 0.006 if v01 < 0.05 else 0.0
	var jiggle := sin(ph) * (0.010 * v01 * rough + idle)
	var sp: MeshInstance3D = kart["sprite"]
	sp.position.y = hop_y + abs(sin(ph * 0.5 + 0.7)) * 0.05 * v01 * rough
	if not kart["views"].is_empty():
		_pick_view(r, dd, t01)
	var view: int = kart["view"]
	var use_drift: bool = kart["views"].is_empty() and r["drift"] and not kart["drift_tex"].is_empty()
	var info: Dictionary = kart["drift_tex"] if use_drift else kart["rear"]
	var h: float = kart["h"]
	if use_drift:
		h *= info["px"].y / kart["rear"]["px"].y * 0.87
	var side_view := view > 0
	if side_view:
		info = kart["views"][view]
		h = VIEW_WIDTH * float(kart["views"][1]["ratio"])
	sp.scale = Vector3(h / info["ratio"], h, 1.0)
	var m: ShaderMaterial = kart["mat"]
	m.set_shader_parameter("tex", info["tex"])
	m.set_shader_parameter("rect", info["rect"])
	m.set_shader_parameter("wheels", 0.0 if use_drift or side_view else 1.0)
	m.set_shader_parameter("flip", 1.0 if (use_drift and dd > 0.0) or (side_view and kart["view_left"]) else 0.0)
	m.set_shader_parameter("spin", r["spin"])
	m.set_shader_parameter("lean", 0.0 if use_drift else float(r["lean"]) * (0.5 if side_view else 1.0))
	m.set_shader_parameter("roll", r["roll"])
	m.set_shader_parameter("yaw", 0.0 if use_drift or side_view else r["yaw"])
	m.set_shader_parameter("bob", jiggle * 1.6)
	m.set_shader_parameter("squash", float(r["squash"]) + jiggle)
	# 打滑：整台車左右甩
	if float(r["spin_timer"]) > 0.0 and kart["views"].is_empty():
		m.set_shader_parameter("yaw", sin(race_time * 16.0) * 0.9)
		m.set_shader_parameter("roll", sin(race_time * 16.0) * 0.12)
	kart["rig"].rotation.y = float(r["heading"])
	# 氮氣火焰
	var on: bool = float(r["boost"]) > 0.0 and spd > 4.0 and float(r["spin_timer"]) <= 0.0
	for fl in kart["flames"]:
		fl.visible = on
		if on:
			var k := randf_range(0.75, 1.25) * float(r.get("boost_power", 1.2)) / 1.25
			fl.scale = Vector3(1.0, k, 1.0)
	# 火花分三段：藍→橘→紫
	var ch := float(r["charge"])
	var tier := Color(0.45, 0.80, 1.0) if ch < 1.0 else (Color(1.0, 0.60, 0.15) if ch < 1.8 else Color(0.95, 0.40, 1.0))
	for cp in kart["sparks"]:
		cp.emitting = r["drift"] and ch > 0.45 and hop_y <= 0.0
		cp.color = tier
	# 胎痕
	if r["drift"] and hop_y <= 0.0:
		r["skid_d"] = float(r["skid_d"]) + spd * dt
		if float(r["skid_d"]) > 1.0:
			r["skid_d"] = 0.0
			var hd := float(r["heading"])
			var side := Vector2(cos(hd), -sin(hd))
			var bk := Vector2(sin(hd), cos(hd)) * -0.8
			for sx in [-1.35, 1.35]:
				var p: Vector2 = Vector2(r["pos"]) + bk + side * sx
				skid_mm.set_instance_transform(skid_i, Transform3D(Basis(Vector3.UP, float(r["vel_ang"])), Vector3(p.x, height_at(p, int(r["idx"])) + 0.045, p.y)))
				skid_i = (skid_i + 1) % skid_mm.instance_count

func update_visual(r: Dictionary, dt: float) -> void:
	animate_kart(r, dt)
	var y := height_at(r["pos"], int(r["idx"]))
	var kart: Dictionary = r["kart"]
	var root: Node3D = kart["root"]
	root.position = Vector3(r["pos"].x, y, r["pos"].y)
	var tint := Color.WHITE
	if float(r["spin_timer"]) > 0.0:
		tint = Color(1.0, 0.72, 0.72)
	elif float(r["star_timer"]) > 0.0:
		tint = Color.from_hsv(fmod(race_time * 2.5, 1.0), 0.25, 1.15)
	kart["mat"].set_shader_parameter("tint", Vector4(tint.r, tint.g, tint.b, 1.0))

	var bubble: MeshInstance3D = kart["bubble"]
	bubble.visible = float(r["shield_timer"]) > 0.0
	if bubble.visible:
		bubble.rotation.y += dt * 1.8
	var aura: MeshInstance3D = kart["aura"]
	aura.visible = float(r["star_timer"]) > 0.0
	if aura.visible:
		aura.rotation.y += dt * 6.0

	# Drift / boost smoke puffs
	if started and (r["drift"] or float(r["boost"]) > 0.0):
		r["puff_t"] = float(r["puff_t"]) - dt
		if float(r["puff_t"]) <= 0.0:
			r["puff_t"] = 0.06 if r["is_player"] else 0.09
			var back := -Vector2(sin(float(r["heading"])), cos(float(r["heading"])))
			var side_v := Vector2(-back.y, back.x)
			for w_s in [-1.35, 1.35]:
				var wp: Vector2 = Vector2(r["pos"]) + back * 0.7 + side_v * w_s
				var lv: float = float(r["charge"]) if r["drift"] else 2.2
				spawn_puff(wp, y + 0.35, lv, r["is_player"], Vector3(back.x * 2.0, 1.3, back.y * 2.0))

func spawn_puff(p: Vector2, y: float, level: float, is_player: bool, vel: Vector3) -> void:
	var sp: Sprite3D
	if puff_pool.size() > 0:
		sp = puff_pool.pop_back()
		sp.visible = true
	else:
		sp = make_sprite(tex["puff_cloud"], 1.8)
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		world.add_child(sp)
	sp.position = Vector3(p.x, y, p.y)
	var col := Color(0.98, 0.98, 1.0, 0.90)
	sp.modulate = col
	var sc := 0.42 if is_player else 0.5
	sp.scale = Vector3(sc, sc, sc)
	puffs.append({"node": sp, "vel": vel, "life": 0.58, "max_life": 0.58, "base_sc": sc})

func update_puffs(dt: float) -> void:
	var i := puffs.size() - 1
	while i >= 0:
		var pf: Dictionary = puffs[i]
		pf["life"] = float(pf["life"]) - dt
		var sp: Sprite3D = pf["node"]
		if float(pf["life"]) <= 0.0:
			sp.visible = false
			puff_pool.append(sp)
			puffs.remove_at(i)
		else:
			sp.position += Vector3(pf["vel"]) * dt
			var frac: float = float(pf["life"]) / float(pf["max_life"])
			var sc: float = float(pf["base_sc"]) * (1.0 + (1.0 - frac) * 1.4)
			sp.scale = Vector3(sc, sc, sc)
			sp.modulate.a = frac * 0.5
		i -= 1

func collide() -> void:
	for i in racers.size():
		for j in range(i + 1, racers.size()):
			var a: Dictionary = racers[i]
			var b: Dictionary = racers[j]
			var d := Vector2(b["pos"]) - Vector2(a["pos"])
			var dist := d.length()
			if dist > 0.001 and dist < 2.8:
				if a["ctl"] == "remote" or b["ctl"] == "remote":
					collide_remote(a, b, d, dist)
					continue
				var push := d.normalized() * (2.8 - dist) * 0.5
				if float(a["star_timer"]) > 0.0 and float(b["star_timer"]) <= 0.0:
					hit_racer(b)
					b["pos"] = Vector2(b["pos"]) + push * 2.5
				elif float(b["star_timer"]) > 0.0 and float(a["star_timer"]) <= 0.0:
					hit_racer(a)
					a["pos"] = Vector2(a["pos"]) - push * 2.5
				else:
					a["pos"] = Vector2(a["pos"]) - push
					b["pos"] = Vector2(b["pos"]) + push

# 對方的車由對方手機推開，這裡只移動自己負責的那一台
func collide_remote(a: Dictionary, b: Dictionary, d: Vector2, dist: float) -> void:
	if a["ctl"] == "remote" and b["ctl"] == "remote":
		return
	var mine: Dictionary = b if a["ctl"] == "remote" else a
	var other: Dictionary = a if a["ctl"] == "remote" else b
	var away := d.normalized() if mine == b else -d.normalized()
	var amt := (2.8 - dist) * 0.5
	if float(other["star_timer"]) > 0.0 and float(mine["star_timer"]) <= 0.0:
		hit_racer(mine)
		amt *= 2.5
	elif float(mine["star_timer"]) > 0.0:
		return
	mine["pos"] = Vector2(mine["pos"]) + away * amt

func update_items(dt: float) -> void:
	for box_d in item_boxes:
		var n: Node3D = box_d["node"]
		if not box_d["active"]:
			box_d["timer"] = float(box_d["timer"]) - dt
			if float(box_d["timer"]) <= 0.0:
				box_d["active"] = true
				n.visible = true
			continue
		n.rotation.y += dt * 1.8
		n.position.y = float(box_d["base_y"]) + sin(race_time * 3.0 + float(box_d["phase"])) * 0.28
		for r in racers:
			if Vector2(r["pos"]).distance_to(Vector2(box_d["pos"])) < 2.35:
				box_d["active"] = false
				box_d["timer"] = 4.5
				n.visible = false
				if str(r["item"]) == "" and r["ctl"] != "remote":
					r["item"] = GameData.roll_item(rank_of(r))
					r["roulette_timer"] = 0.65
					if r["is_player"]:
						AudioManager.play_sfx("sfx_item_get")
				break

	# Projectiles (bouncy jelly & whirlwind top ring)
	var pi := projectiles.size() - 1
	while pi >= 0:
		var pr: Dictionary = projectiles[pi]
		pr["life"] = float(pr["life"]) - dt
		var node: MeshInstance3D = pr["node"]
		if float(pr["life"]) <= 0.0:
			node.queue_free()
			projectiles.remove_at(pi)
			pi -= 1
			continue
		if str(pr.get("kind", "")) == "top_ring":
			var sc := 1.0 + (0.55 - float(pr["life"])) * 11.0
			node.scale = Vector3(sc, 1.0, sc)
		else:
			pr["phase"] = float(pr["phase"]) + dt * 11.0
			var pos: Vector2 = Vector2(pr["pos"]) + Vector2(pr["dir"]) * float(pr["speed"]) * dt
			var ni := nearest_index(pos, int(pr["idx"]))
			# Steer gently along track centerline
			var td := tangents[ni]
			pr["dir"] = Vector2(pr["dir"]).lerp(td, min(1.0, dt * 3.5)).normalized()
			pr["pos"] = pos
			pr["idx"] = ni
			var y := height_at(pos, ni)
			node.position = Vector3(pos.x, y + 0.85 + abs(sin(float(pr["phase"]))) * 1.4, pos.y)
			node.rotation.x += dt * 7.0
			for r in racers:
				if r["id"] == pr["owner"]: continue
				if Vector2(r["pos"]).distance_to(pos) < 2.4:
					hit_racer(r)
					node.queue_free()
					projectiles.remove_at(pi)
					break
		pi -= 1

	# Smoke hazards
	var si := smoke_hazards.size() - 1
	while si >= 0:
		var sh: Dictionary = smoke_hazards[si]
		sh["life"] = float(sh["life"]) - dt
		if float(sh["life"]) <= 0.0:
			for sn in sh["nodes"]:
				sn.queue_free()
			smoke_hazards.remove_at(si)
		else:
			for r in racers:
				if r["id"] == sh["owner"] and float(sh["life"]) > 6.0: continue
				if Vector2(r["pos"]).distance_to(Vector2(sh["pos"])) < 3.4:
					r["smoke_slow"] = 0.75
		si -= 1

func update_camera(dt: float, snap := false) -> void:
	var p: Dictionary = player
	var boosting: bool = float(p["boost"]) > 0.0
	var v01: float = clamp(abs(float(p["speed"])) / BASE_SPEED, 0.0, 1.35)
	var want_yaw: float = float(p["heading"])
	if p["drift"]:
		want_yaw = lerp_angle(float(p["vel_ang"]), float(p["heading"]), 0.30)
	# 鏡頭略慢於車頭：轉彎時看得到車身甩出去
	cam_yaw = want_yaw if snap else lerp_angle(cam_yaw, want_yaw, min(1.0, 5.2 * dt))
	var fwd := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var right := Vector3(-cos(cam_yaw), 0, sin(cam_yaw))
	var py := height_at(p["pos"], int(p["idx"]))
	var target := Vector3(p["pos"].x, py, p["pos"].y)
	var want_side: float = (-1.25 * float(p["drift_dir"])) if p["drift"] else 0.0
	cam_side = want_side if snap else lerp(cam_side, want_side, min(1.0, 4.5 * dt))
	# 越快鏡頭越低、越遠、視野越廣
	var want_fov := 57.0 + v01 * 8.0 + (9.0 if boosting else 0.0)
	cam_fov = want_fov if snap else lerp(cam_fov, want_fov, min(1.0, (6.0 if boosting else 2.6) * dt))
	var back := 4.75 + v01 * 0.25 + (0.45 if boosting else 0.0)
	var desired := target - fwd * back + right * cam_side + Vector3(0, 2.95 - v01 * 0.25, 0)
	# 水平位置緊跟，高度稍微延遲，過坡才有起伏
	cam_pos.x = desired.x; cam_pos.z = desired.z
	cam_pos.y = desired.y if snap else lerp(cam_pos.y, desired.y, min(1.0, 9.0 * dt))
	var on_edge: bool = abs(lateral_of(p["pos"], int(p["idx"]))) > ROAD_HALF - 0.3 and v01 > 0.2
	cam_shake = max(0.0, cam_shake - dt * 1.6)
	var amp := cam_shake * 0.35 + (0.035 if on_edge else 0.0) + (0.022 if boosting else 0.0) + v01 * 0.006
	var jit := Vector3(sin(race_time * 61.0), sin(race_time * 73.0 + 1.0), 0) * amp
	cam.global_position = cam_pos + right * jit.x + Vector3(0, jit.y, 0)
	var look_idx: int = (int(p["idx"]) + 16) % n_pts
	var look_y: float = lerp(py, elev[look_idx], 0.55) + 1.25
	var look := target + fwd * 16.0 + right * (cam_side * 0.25)
	look.y = look_y
	cam.look_at(look, Vector3.UP)
	cam.rotate_object_local(Vector3.FORWARD, -float(p["roll"]) * 0.55)
	cam.fov = cam_fov
	if speed_lines:
		var k: float = clamp((v01 - 0.72) * 0.75, 0.0, 0.32) + (0.6 if boosting else 0.0)
		var cur: float = speed_lines.get_meta("k", 0.0)
		cur = lerp(cur, k, min(1.0, 7.0 * dt))
		speed_lines.set_meta("k", cur)
		speed_lines.visible = cur > 0.02
		speed_lines.material.set_shader_parameter("k", cur)
	if backdrop:
		backdrop.position = Vector3(cam.global_position.x, cam.global_position.y - 16.0, cam.global_position.z)

func _exit_tree() -> void:
	AudioManager.stop_drive_sound()

func _physics_process(dt: float) -> void:
	if paused and not online:
		return
	if waiting_go:
		var el := NetworkManager.go_elapsed()
		if el >= 0.0:
			waiting_go = false
			countdown = max(0.01, countdown - el)
		else:
			item_just_pressed = false
			update_camera(dt)
			hide_near_camera()
			update_hud()
			return
	if countdown > 0.0:
		countdown -= dt
		var ci := int(ceil(countdown))
		if ci < last_count_int and ci > 0:
			last_count_int = ci
			AudioManager.play_sfx("sfx_count")
		if countdown <= 0.0:
			started = true
			AudioManager.play_sfx("sfx_go")
			# Check Rocket Start!
			var gas_now: bool = key_gas or touch_ids.values().has("gas") or autopilot
			var brake_now: bool = key_brake or touch_ids.values().has("brake")
			if gas_now and not brake_now and not rocket_checked:
				rocket_checked = true
				player["boost"] = 1.45
				player["boost_power"] = 1.30
				player["speed"] = 24.0
				AudioManager.play_sfx("sfx_boost", 1.2)
				show_banner("完美起跑！！", Color(1.0, 0.86, 0.18), 1.6)
	elif not started:
		started = true

	if started and (online or not finished):
		race_time += dt
	if banner_timer > 0.0:
		banner_timer = max(0.0, banner_timer - dt)

	for r in racers:
		var ctrl: Array
		if r["ctl"] == "remote":
			update_remote(r, dt)
			continue
		if r["is_player"]:
			ctrl = player_input()
		else:
			ctrl = ai_control(r, dt)
		if r["finished"]:
			if online:
				# 已完賽的車自動繞場，不要停在終點擋到別人
				ctrl = [ai_control(r, 0.0)[0], true, false, false]
			else:
				ctrl = [ctrl[0], false, false, false]
		update_racer(r, ctrl, dt)

	collide()
	update_items(dt)
	update_puffs(dt)
	update_camera(dt)
	hide_near_camera()
	update_hud()

	if online:
		net_accum += dt
		if net_accum >= NET_SEND:
			net_accum = fmod(net_accum, NET_SEND)
			var rows := []
			for r in racers:
				if NetworkManager.is_host or r["is_player"]:
					rows.append(pack_racer(r))
			NetworkManager.send_states(rows, snapped(race_time, 0.01), snapped(wait_left, 0.1))
		if NetworkManager.is_host:
			_host_check_end()
	elif finished:
		# Race finish transition
		finish_delay -= dt
		if finish_delay <= 0.0:
			_emit_final_results()

	# Demo screenshot hook
	if demo_shot_frame > 0:
		if demo_frame_count == 25 and str(player["item"]) == "":
			player["item"] = "star"
		demo_frame_count += 1
		if demo_frame_count == demo_shot_frame:
			var img := get_viewport().get_texture().get_image()
			img.save_png(demo_shot_path)
			print("SAVED_DEMO_SHOT:", demo_shot_path)
			get_tree().quit()

# ------------------------------------------------------------ 連線同步
func pack_racer(r: Dictionary) -> Array:
	var fl := (1 if r["drift"] else 0) | (2 if float(r["drift_dir"]) < 0.0 else 0) | (4 if r["finished"] else 0)
	return [
		r["id"], snapped(r["pos"].x, 0.01), snapped(r["pos"].y, 0.01), snapped(float(r["heading"]), 0.001), snapped(float(r["vel_ang"]), 0.001),
		snapped(float(r["speed"]), 0.1), int(r["lap"]), int(r["debt"]), fl, snapped(float(r["charge"]), 0.1), snapped(float(r["boost"]), 0.1),
		snapped(float(r["spin_timer"]), 0.1), snapped(float(r["shield_timer"]), 0.1), snapped(float(r["star_timer"]), 0.1), snapped(float(r["finish_time"]), 0.01),
	]

func _on_net_states(rows: Array, host_time: float, w: float) -> void:
	if not online:
		return
	if host_time >= 0.0:
		wait_left = w
		# 手機切到背景再回來時，計時對齊房主
		if started and abs(host_time - race_time) > 0.5:
			race_time = host_time
	for row in rows:
		if typeof(row) != TYPE_ARRAY or row.size() < 15:
			continue
		for r in racers:
			if r["id"] == str(row[0]) and r["ctl"] == "remote":
				var va := float(row[4])
				var sp := float(row[5])
				# 以約 60 毫秒的傳輸延遲往前推估
				r["net_pos"] = Vector2(float(row[1]), float(row[2])) + Vector2(sin(va), cos(va)) * sp * 0.06
				r["net_head"] = float(row[3])
				r["net_age"] = 0.0
				r["vel_ang"] = va
				r["speed"] = sp
				r["lap"] = int(row[6])
				r["debt"] = int(row[7])
				var fl := int(row[8])
				r["drift"] = (fl & 1) != 0
				r["drift_dir"] = -1.0 if (fl & 2) != 0 else 1.0
				r["finished"] = (fl & 4) != 0
				r["charge"] = float(row[9])
				r["boost"] = float(row[10])
				r["spin_timer"] = float(row[11])
				r["shield_timer"] = float(row[12])
				r["star_timer"] = float(row[13])
				r["finish_time"] = float(row[14])

func update_remote(r: Dictionary, dt: float) -> void:
	for k in ["boost", "spin_timer", "shield_timer", "star_timer"]:
		r[k] = max(0.0, float(r[k]) - dt)
	if r.has("net_pos"):
		r["net_age"] = float(r["net_age"]) + dt
		# 封包遲到時最多推估半秒，避免車子衝出賽道
		if float(r["net_age"]) < 0.5:
			r["net_pos"] = Vector2(r["net_pos"]) + Vector2(sin(float(r["vel_ang"])), cos(float(r["vel_ang"]))) * float(r["speed"]) * dt
		var gap := Vector2(r["net_pos"]).distance_to(Vector2(r["pos"]))
		r["pos"] = Vector2(r["net_pos"]) if gap > 14.0 else Vector2(r["pos"]).lerp(Vector2(r["net_pos"]), min(1.0, 14.0 * dt))
		r["heading"] = lerp_angle(float(r["heading"]), float(r["net_head"]), min(1.0, 12.0 * dt))
		var ni := nearest_index(r["pos"], -1 if gap > 14.0 else int(r["idx"]))
		r["idx"] = ni
		r["last_idx"] = ni
		r["prog"] = float(ni) / float(n_pts)
	update_visual(r, dt)

func _on_net_item(ev: Dictionary) -> void:
	if not online:
		return
	for r in racers:
		if r["id"] == str(ev.get("id", "")) and r["ctl"] == "remote":
			var keep_pos: Vector2 = r["pos"]
			var keep_head: float = r["heading"]
			r["pos"] = Vector2(float(ev.get("x", keep_pos.x)), float(ev.get("z", keep_pos.y)))
			r["heading"] = float(ev.get("h", keep_head))
			r["idx"] = nearest_index(r["pos"])
			fire_item(r, str(ev["item"]))
			r["pos"] = keep_pos
			r["heading"] = keep_head
			r["idx"] = nearest_index(keep_pos)
			return

func _on_net_player_left(_slot: int, pname: String, racer: String) -> void:
	if not online:
		return
	show_banner("%s 已離線，由 AI 接手" % pname, Color(1.0, 0.82, 0.5), 2.2)
	for r in racers:
		if r["id"] == racer:
			_to_ai(r, NetworkManager.is_host)

func _to_ai(r: Dictionary, drive_here: bool) -> void:
	r["is_human"] = false
	r["net_name"] = ""
	if r["kart"].has("tag"):
		r["kart"]["tag"].visible = false
	if drive_here and r["ctl"] == "remote":
		r["ctl"] = "ai"
		r["item"] = ""

func _on_net_host_lost() -> void:
	if not online:
		return
	online = false
	waiting_go = false
	wait_left = -1.0
	for r in racers:
		if not r["is_player"]:
			_to_ai(r, true)
	if not started:
		countdown = max(countdown, 0.01)
	finish_delay = 1.5
	show_banner("與房主斷線，改為單機繼續", Color(1.0, 0.72, 0.45), 2.8)

func _host_check_end() -> void:
	var waiting := false
	var any_done := false
	for r in racers:
		if r["is_human"]:
			if r["finished"]:
				any_done = true
			else:
				waiting = true
	if not any_done:
		return
	if end_deadline < 0.0:
		end_deadline = race_time + END_WAIT
	if not waiting:
		end_deadline = min(end_deadline, race_time + 2.2)
	wait_left = max(0.0, end_deadline - race_time) if waiting else -1.0
	if race_time >= end_deadline:
		_emit_final_results()

func _on_net_results(rows: Array) -> void:
	if not online:
		return
	set_physics_process(false)
	for row in rows:
		row["is_player"] = str(row["id"]) == str(player["id"])
	race_finished.emit(rows)

func raw_progress(r: Dictionary) -> float:
	return float(int(r["lap"]) - int(r["debt"])) + float(r["prog"])

# 排名用：已完賽者依完賽時間固定名次
func progress(r: Dictionary) -> float:
	if r["finished"]:
		return 100000.0 - float(r["finish_time"])
	return raw_progress(r)

func lead_human_progress() -> float:
	var best := raw_progress(player)
	for r in racers:
		if r["is_human"]:
			best = max(best, raw_progress(r))
	return best

func _emit_final_results() -> void:
	set_physics_process(false)
	var sorted := racers.duplicate()
	sorted.sort_custom(func(a, b):
		if a["finished"] and b["finished"]:
			return float(a["finish_time"]) < float(b["finish_time"])
		if a["finished"] != b["finished"]:
			return a["finished"]
		return raw_progress(a) > raw_progress(b)
	)
	var out := []
	for i in sorted.size():
		var r: Dictionary = sorted[i]
		var est_t: float = float(r["finish_time"]) if r["finished"] else (race_time + (GameData.LAPS + 1.0 - raw_progress(r)) * 27.0 + i * 0.4)
		out.append({
			"id": r["id"],
			"name": r["name"] if r["net_name"] == "" else "%s・%s" % [r["net_name"], r["name"]],
			"time": est_t,
			"is_player": r["is_player"],
			"is_human": r["is_human"],
		})
	if online and NetworkManager.is_host:
		NetworkManager.host_send_results(out)
	race_finished.emit(out)

func mk_label(size: int, pos: Vector2, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font_bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.24, 0.14, 0.22, 0.92))
	l.add_theme_constant_override("outline_size", max(4, size / 7))
	l.position = pos
	return l

func build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)

	# 高速集中線（放在所有介面下層）
	speed_lines = ColorRect.new()
	speed_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	speed_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slm := ShaderMaterial.new(); var sls := Shader.new()
	sls.code = """
shader_type canvas_item;
uniform float k = 0.0;
float h(float n) { return fract(sin(n * 91.7) * 43758.5); }
void fragment() {
	vec2 p = (UV - vec2(0.5, 0.46)) * vec2(1.75, 1.0);
	float a = atan(p.y, p.x) * 22.0;
	float c = floor(a), f = abs(fract(a) - 0.5) * 2.0;
	float t = floor(TIME * 20.0);
	float on = step(0.62, h(c + t * 7.0));
	float r = length(p);
	float start = 0.50 + 0.26 * h(c * 3.1 + t);
	COLOR = vec4(1.0, 1.0, 1.0, on * (1.0 - smoothstep(0.1, 0.75, f)) * smoothstep(start, start + 0.32, r) * k);
}
"""
	slm.shader = sls; speed_lines.material = slm; speed_lines.visible = false
	hud.add_child(speed_lines)
	lbl_speed = mk_label(34, Vector2.ZERO, Color.WHITE)
	lbl_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_speed.size = Vector2(300, 50)
	hud.add_child(lbl_speed)

	lbl_pos = mk_label(44, Vector2(26, 14), Color.WHITE)
	hud.add_child(lbl_pos)

	lbl_track = mk_label(18, Vector2(28, 66), Color(1.0, 0.96, 0.85))
	lbl_track.text = "%s · %s" % [track_cfg["name"], GameData.selected_difficulty]
	hud.add_child(lbl_track)

	lbl_lap = mk_label(30, Vector2(1060, 14), Color.WHITE)
	hud.add_child(lbl_lap)

	lbl_time = mk_label(24, Vector2(1060, 52), Color(1.0, 0.96, 0.88))
	hud.add_child(lbl_time)

	# Item display badge (top-center)
	var item_box_panel := PanelContainer.new()
	item_box_panel.anchor_left = 0.5; item_box_panel.anchor_right = 0.5
	item_box_panel.anchor_top = 0.0; item_box_panel.anchor_bottom = 0.0
	item_box_panel.offset_left = -58; item_box_panel.offset_right = 58
	item_box_panel.offset_top = 12; item_box_panel.offset_bottom = 104
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.18, 0.16, 0.26, 0.58)
	psb.border_color = Color(1.0, 0.88, 0.42, 0.92)
	psb.set_border_width_all(3)
	psb.set_corner_radius_all(18)
	item_box_panel.add_theme_stylebox_override("panel", psb)
	hud.add_child(item_box_panel)

	var ivbox := VBoxContainer.new()
	ivbox.alignment = BoxContainer.ALIGNMENT_CENTER
	item_box_panel.add_child(ivbox)
	item_tex_rect = TextureRect.new()
	item_tex_rect.custom_minimum_size = Vector2(56, 56)
	item_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ivbox.add_child(item_tex_rect)
	item_label = Label.new()
	item_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	item_label.add_theme_font_override("font", font_bold)
	item_label.add_theme_font_size_override("font_size", 13)
	item_label.add_theme_color_override("font_color", Color.WHITE)
	ivbox.add_child(item_label)

	# Countdown & center banner
	lbl_count = mk_label(92, Vector2(0, 195), Color(1.0, 0.92, 0.24))
	lbl_count.set_anchors_preset(Control.PRESET_TOP_WIDE)
	lbl_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(lbl_count)

	lbl_banner = mk_label(46, Vector2(0, 128), Color(1.0, 0.90, 0.25))
	lbl_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	lbl_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(lbl_banner)

	# Pause / Exit button
	var btn_pause := Button.new()
	btn_pause.text = "選單" if online else "暫停"
	btn_pause.position = Vector2(26, 98)
	btn_pause.custom_minimum_size = Vector2(78, 36)
	btn_pause.add_theme_font_override("font", font_bold)
	btn_pause.add_theme_font_size_override("font_size", 16)
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.20, 0.18, 0.28, 0.65)
	bsb.border_color = Color(1, 1, 1, 0.7)
	bsb.set_border_width_all(2)
	bsb.set_corner_radius_all(12)
	btn_pause.add_theme_stylebox_override("normal", bsb)
	btn_pause.pressed.connect(_toggle_pause)
	hud.add_child(btn_pause)

	minimap = MiniMap.new()
	minimap.set_meta("main", self)
	hud.add_child(minimap)

	boost_bar = BoostBar.new()
	boost_bar.set_meta("main", self)
	hud.add_child(boost_bar)

	if show_touch:
		touch_ui = TouchControls.new()
		touch_ui.set_meta("main", self)
		hud.add_child(touch_ui)

	# Pause overlay
	pause_panel = PanelContainer.new()
	pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	pause_panel.offset_left = -180; pause_panel.offset_right = 180
	pause_panel.offset_top = -110; pause_panel.offset_bottom = 110
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.99, 0.96, 0.92, 0.97)
	pstyle.border_color = Color(0.95, 0.48, 0.56)
	pstyle.set_border_width_all(4)
	pstyle.set_corner_radius_all(24)
	pause_panel.add_theme_stylebox_override("panel", pstyle)
	var pv := VBoxContainer.new()
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_theme_constant_override("separation", 14)
	pause_panel.add_child(pv)
	var pt := Label.new(); pt.text = "連線比賽不會暫停" if online else "比賽暫停"
	pt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pt.add_theme_font_override("font", font_bold); pt.add_theme_font_size_override("font_size", 30)
	pt.add_theme_color_override("font_color", Color(0.28, 0.18, 0.24))
	pv.add_child(pt)
	var b_res := Button.new(); b_res.text = "繼續比賽"
	b_res.add_theme_font_override("font", font_bold); b_res.add_theme_font_size_override("font_size", 22)
	b_res.pressed.connect(_toggle_pause)
	pv.add_child(b_res)
	var b_quit := Button.new(); b_quit.text = "離開比賽" if online else "返回主選單"
	b_quit.add_theme_font_override("font", font_bold); b_quit.add_theme_font_size_override("font_size", 22)
	b_quit.pressed.connect(func(): AudioManager.play_sfx("sfx_click"); exit_requested.emit())
	pv.add_child(b_quit)
	pause_panel.visible = false
	hud.add_child(pause_panel)

func _toggle_pause() -> void:
	paused = not paused
	AudioManager.stop_drive_sound()
	pause_panel.visible = paused
	AudioManager.play_sfx("sfx_click")

func rank_of(r: Dictionary) -> int:
	var mine := progress(r)
	var rk := 1
	for o in racers:
		if o["id"] != r["id"] and progress(o) > mine:
			rk += 1
	return rk

func update_hud() -> void:
	var vs := get_viewport().get_visible_rect().size
	if GameData.mode == "time_trial":
		lbl_pos.text = "計時賽"
	else:
		lbl_pos.text = "第 %d 名" % rank_of(player)
	lbl_lap.text = "圈數 %d/%d" % [min(int(player["lap"]), GameData.LAPS), GameData.LAPS]
	lbl_time.text = "時間 " + GameData.fmt_time(float(player["finish_time"]) if player["finished"] else race_time)
	lbl_lap.position = Vector2(vs.x - 210, 14)
	lbl_time.position = Vector2(vs.x - 210, 52)
	var kmh := int(round(abs(float(player["speed"])) * 4.2))
	lbl_speed.text = ("倒車 %d" if float(player["speed"]) < -0.5 else "%d km/h") % kmh
	lbl_speed.position = Vector2(vs.x * 0.5 - 150.0 - 205.0 * min(vs.x / 1280.0, vs.y / 720.0), vs.y - 48.0 * min(vs.x / 1280.0, vs.y / 720.0) - 14.0)
	lbl_speed.add_theme_color_override("font_color", Color(1.0, 0.80, 0.25) if float(player["boost"]) > 0.0 else Color.WHITE)

	lbl_count.add_theme_font_size_override("font_size", 46 if waiting_go else 92)
	if waiting_go:
		lbl_count.text = "等待所有玩家載入中…"
		lbl_count.visible = true
	elif countdown > 0.0:
		lbl_count.text = str(int(ceil(countdown)))
		lbl_count.visible = true
	elif race_time < 0.75:
		lbl_count.text = "衝啊！"
		lbl_count.visible = true
	else:
		lbl_count.visible = false

	if banner_timer > 0.0:
		lbl_banner.text = banner_text
		lbl_banner.add_theme_color_override("font_color", banner_color)
		lbl_banner.visible = true
	elif online and wait_left > 0.0:
		lbl_banner.text = "已完賽！等待其他玩家（%d 秒）" % int(ceil(wait_left)) if player["finished"] else "有玩家完賽了！剩 %d 秒" % int(ceil(wait_left))
		lbl_banner.add_theme_color_override("font_color", Color(1.0, 0.92, 0.55))
		lbl_banner.visible = true
	else:
		lbl_banner.visible = false

	# Item HUD
	if GameData.mode == "time_trial":
		item_tex_rect.texture = tex["item_star"]
		item_label.text = "加速 x%d" % int(player["tt_boosts"])
	elif float(player["roulette_timer"]) > 0.0:
		var keys := GameData.ITEMS.keys()
		var k: String = keys[int(race_time * 18.0) % keys.size()]
		item_tex_rect.texture = tex["item_" + k]
		item_label.text = "抽取中..."
	elif str(player["item"]) != "":
		var k: String = str(player["item"])
		item_tex_rect.texture = tex["item_" + k]
		item_label.text = GameData.ITEMS[k]["name"]
	else:
		item_tex_rect.texture = null
		item_label.text = "無道具"

func button_at(p: Vector2) -> String:
	var vs := get_viewport().get_visible_rect().size
	var s: float = min(vs.x / 1280.0, vs.y / 720.0)
	var b_left := Vector2(80 * s, vs.y - 84 * s)
	var b_right := Vector2(204 * s, vs.y - 84 * s)
	var b_gas := Vector2(vs.x - 80 * s, vs.y - 86 * s)
	var b_drift := Vector2(vs.x - 210 * s, vs.y - 102 * s)
	var b_item := Vector2(vs.x - 94 * s, vs.y - 216 * s)
	var b_brake := Vector2(vs.x - 318 * s, vs.y - 92 * s)
	if p.distance_to(b_left) < 58 * s: return "left"
	if p.distance_to(b_right) < 58 * s: return "right"
	# 加速踏板 74x112（外加少量觸控緩衝）
	if abs(p.x - b_gas.x) < 41 * s and abs(p.y - b_gas.y) < 60 * s: return "gas"
	if p.distance_to(b_drift) < 56 * s: return "drift"
	if p.distance_to(b_item) < 54 * s: return "item"
	# 煞車踏板 100x70（外加少量觸控緩衝）
	if abs(p.x - b_brake.x) < 54 * s and abs(p.y - b_brake.y) < 39 * s: return "brake"
	var b_rev := Vector2(vs.x - 318 * s, vs.y - 188 * s)
	if abs(p.x - b_rev.x) < 54 * s and abs(p.y - b_rev.y) < 39 * s: return "reverse"
	return ""

func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: int = event.keycode
		if k == KEY_LEFT or k == KEY_A: key_left = event.pressed
		if k == KEY_RIGHT or k == KEY_D: key_right = event.pressed
		if k == KEY_UP or k == KEY_W: key_gas = event.pressed
		if k == KEY_SHIFT or k == KEY_Z: key_drift = event.pressed
		if k == KEY_DOWN or k == KEY_S: key_brake = event.pressed
		if k == KEY_R: key_reverse = event.pressed
		if (k == KEY_SPACE or k == KEY_E or k == KEY_X) and event.pressed and not event.echo:
			item_just_pressed = true
		if k == KEY_ESCAPE and event.pressed and not event.echo:
			_toggle_pause()
	elif event is InputEventScreenTouch:
		if event.pressed:
			var b := button_at(event.position)
			if b == "item":
				item_just_pressed = true
				item_btn_held = true
			elif b != "":
				touch_ids[event.index] = b
		else:
			touch_ids.erase(event.index)
			item_btn_held = false
	elif event is InputEventScreenDrag:
		var b := button_at(event.position)
		if b != "" and b != "item":
			touch_ids[event.index] = b
		else:
			touch_ids.erase(event.index)

class TouchControls extends Control:
	const STEER_TEX_LEFT := preload("res://assets/ui/steer_left.png")
	const STEER_TEX_RIGHT := preload("res://assets/ui/steer_right.png")
	const STEER_TEX_LEFT_ON := preload("res://assets/ui/steer_left_on.png")
	const STEER_TEX_RIGHT_ON := preload("res://assets/ui/steer_right_on.png")
	# 貼圖以設計尺寸的 2 倍解析度儲存；圓心位於貼圖內 (58, 58)，邏輯尺寸 116x120
	const STEER_TEX_W := 116.0
	const STEER_TEX_H := 120.0
	const STEER_TEX_CX := 58.0
	const STEER_TEX_CY := 58.0

	# 方案二踏板樣式按鍵（與雙箭頭方向鍵同風格），4 倍超取樣後以 2 倍解析度儲存
	const GAS_TEX := preload("res://assets/ui/btn_gas.png")
	const GAS_TEX_ON := preload("res://assets/ui/btn_gas_on.png")
	const BRAKE_TEX := preload("res://assets/ui/btn_brake.png")
	const BRAKE_TEX_ON := preload("res://assets/ui/btn_brake_on.png")
	const REV_TEX := preload("res://assets/ui/btn_reverse.png")
	const REV_TEX_ON := preload("res://assets/ui/btn_reverse_on.png")
	const DRIFT_TEX := preload("res://assets/ui/btn_drift.png")
	const DRIFT_TEX_ON := preload("res://assets/ui/btn_drift_on.png")
	const ITEM_TEX := preload("res://assets/ui/btn_item.png")
	const ITEM_TEX_ON := preload("res://assets/ui/btn_item_on.png")
	const ITEM_TEX_EMPTY := preload("res://assets/ui/btn_item_empty.png")
	# [邏輯寬, 邏輯高, 中心 x, 中心 y]
	const GAS_INFO := [86.0, 128.0, 43.0, 62.0]
	const BRAKE_INFO := [112.0, 86.0, 56.0, 41.0]
	const DRIFT_INFO := [112.0, 116.0, 56.0, 56.0]
	const ITEM_INFO := [108.0, 112.0, 54.0, 54.0]

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw_btn(tex: Texture2D, c: Vector2, info: Array, s: float) -> void:
		var tsize := Vector2(float(info[0]), float(info[1])) * s
		draw_texture_rect(tex, Rect2(c - Vector2(float(info[2]), float(info[3])) * s, tsize), false)
	func _draw() -> void:
		var m = get_meta("main")
		var vs := get_viewport().get_visible_rect().size
		var s: float = min(vs.x / 1280.0, vs.y / 720.0)
		var active: Array = m.touch_ids.values()

		var b_left := Vector2(80 * s, vs.y - 84 * s)
		var b_right := Vector2(204 * s, vs.y - 84 * s)
		# 位置依設計稿 btn_mock/plan2_pedals.png
		var b_gas := Vector2(vs.x - 80 * s, vs.y - 86 * s)
		var b_drift := Vector2(vs.x - 210 * s, vs.y - 102 * s)
		var b_item := Vector2(vs.x - 94 * s, vs.y - 216 * s)
		var b_brake := Vector2(vs.x - 318 * s, vs.y - 92 * s)

		# 轉向鍵：A 雙箭頭樣式（深色半透明圓鈕＋白色外框＋黃色雙箭頭），貼圖以 4 倍超取樣繪製，邊緣平滑
		for pair in [[b_left, active.has("left") or m.key_left, STEER_TEX_LEFT, STEER_TEX_LEFT_ON], [b_right, active.has("right") or m.key_right, STEER_TEX_RIGHT, STEER_TEX_RIGHT_ON]]:
			var c: Vector2 = pair[0]; var on: bool = bool(pair[1])
			var tex: Texture2D = pair[3] if on else pair[2]
			var tsize := Vector2(STEER_TEX_W, STEER_TEX_H) * s
			draw_texture_rect(tex, Rect2(c - Vector2(STEER_TEX_CX, STEER_TEX_CY) * s, tsize), false)

		# 加速踏板：直式圓角踏板＋黃色向上雙箭頭
		var gas_on: bool = active.has("gas") or m.key_gas
		_draw_btn(GAS_TEX_ON if gas_on else GAS_TEX, b_gas, GAS_INFO, s)

		# 煞車踏板：橫式圓角踏板＋黃色向下雙箭頭
		var brake_on: bool = active.has("brake") or m.key_brake
		_draw_btn(BRAKE_TEX_ON if brake_on else BRAKE_TEX, b_brake, BRAKE_INFO, s)

		# 倒車踏板
		var rev_on: bool = active.has("reverse") or m.key_reverse
		_draw_btn(REV_TEX_ON if rev_on else REV_TEX, Vector2(vs.x - 318 * s, vs.y - 188 * s), BRAKE_INFO, s)

		# 漂移鍵：圓鈕＋黃色彎曲甩尾箭頭
		var drift_on: bool = active.has("drift") or m.key_drift
		_draw_btn(DRIFT_TEX_ON if drift_on else DRIFT_TEX, b_drift, DRIFT_INFO, s)

		# 道具鍵：圓鈕＋黃色道具箱外框與問號；沒有道具時用較暗的同風格版本
		var has_it: bool = (str(m.player["item"]) != "" and float(m.player["roulette_timer"]) <= 0.0) or (GameData.mode == "time_trial" and int(m.player["tt_boosts"]) > 0)
		if has_it:
			_draw_btn(ITEM_TEX_ON if m.item_btn_held else ITEM_TEX, b_item, ITEM_INFO, s)
		else:
			_draw_btn(ITEM_TEX_EMPTY, b_item, ITEM_INFO, s)

class MiniMap extends Control:
	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		var m = get_meta("main")
		if m.center.is_empty(): return
		var vs := get_viewport().get_visible_rect().size
		var s: float = min(vs.x / 1280.0, vs.y / 720.0)
		var box_pos := Vector2(vs.x - 166 * s, 96 * s)
		var box_sz := Vector2(142 * s, 118 * s)
		var minv: Vector2 = m.center[0]; var maxv: Vector2 = m.center[0]
		for p in m.center:
			minv = Vector2(min(minv.x, p.x), min(minv.y, p.y))
			maxv = Vector2(max(maxv.x, p.x), max(maxv.y, p.y))
		var span: Vector2 = maxv - minv
		var sc: float = min((box_sz.x - 16 * s) / max(span.x, 1.0), (box_sz.y - 16 * s) / max(span.y, 1.0))
		var off: Vector2 = box_pos + (box_sz - span * sc) * 0.5 - minv * sc
		var pts := PackedVector2Array()
		for i in range(0, m.n_pts, 4):
			pts.append(m.center[i] * sc + off)
		pts.append(pts[0])
		draw_polyline(pts, Color(0.25, 0.16, 0.22, 0.55), 7.0 * s, true)
		draw_polyline(pts, Color(1.0, 0.96, 0.94, 0.92), 4.0 * s, true)
		for r in m.racers:
			var p2: Vector2 = Vector2(r["pos"]) * sc + off
			var col: Color = Color(1.0, 0.45, 0.12) if r["is_player"] else (Color(0.95, 0.75, 0.10) if r["is_human"] else Color(0.32, 0.72, 1.0))
			draw_circle(p2, (5.5 if r["is_player"] else 3.8) * s, Color.WHITE)
			draw_circle(p2, (4.0 if r["is_player"] else 2.8) * s, col)

class BoostBar extends Control:
	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		var m = get_meta("main")
		var p: Dictionary = m.player
		var vs := get_viewport().get_visible_rect().size
		var s: float = min(vs.x / 1280.0, vs.y / 720.0)
		var w := 210 * s; var h := 14 * s
		var pos := Vector2((vs.x - w) * 0.5, vs.y - 30 * s)
		draw_rect(Rect2(pos, Vector2(w, h)), Color(0.18, 0.16, 0.22, 0.55), true)
		var frac: float = clamp(float(p["charge"]) / 2.0, 0.0, 1.0) if p["drift"] else clamp(float(p["boost"]) / 1.5, 0.0, 1.0)
		var col := Color(0.86, 0.42, 1.0) if float(p["charge"]) >= 1.8 else (Color(1.0, 0.56, 0.20) if float(p["charge"]) >= 1.0 or float(p["boost"]) > 0.0 else Color(0.42, 0.82, 1.0))
		if frac > 0.01:
			draw_rect(Rect2(pos, Vector2(w * frac, h)), col, true)
		draw_rect(Rect2(pos, Vector2(w, h)), Color(1, 1, 1, 0.72), false, 2.0 * s)
