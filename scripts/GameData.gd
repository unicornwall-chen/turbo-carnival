extends Node

const LAPS := 3
const CUP_POINTS := [15, 12, 10, 8, 6, 4, 2, 1]

const DIFFICULTIES := {
	"50cc": {"label": "50cc 輕鬆", "speed_mul": 0.84, "ai_skill": 0.86},
	"100cc": {"label": "100cc 標準", "speed_mul": 1.00, "ai_skill": 0.96},
	"150cc": {"label": "150cc 狂飆", "speed_mul": 1.15, "ai_skill": 1.05},
}

const RACERS := [
	{"id": "fox",     "name": "狐狸小傑",   "color": Color(0.95, 0.48, 0.18), "speed": 4, "accel": 4, "handling": 4, "spd_mul": 1.01, "acc_mul": 1.02, "hdl_mul": 1.02},
	{"id": "penguin", "name": "企鵝船長",   "color": Color(0.18, 0.48, 0.86), "speed": 4, "accel": 3, "handling": 5, "spd_mul": 1.00, "acc_mul": 0.98, "hdl_mul": 1.07},
	{"id": "robot",   "name": "貝塔機甲",   "color": Color(0.24, 0.76, 0.88), "speed": 5, "accel": 3, "handling": 3, "spd_mul": 1.05, "acc_mul": 0.97, "hdl_mul": 0.96},
	{"id": "bear",    "name": "蜂蜜大熊",   "color": Color(0.84, 0.62, 0.22), "speed": 5, "accel": 2, "handling": 3, "spd_mul": 1.06, "acc_mul": 0.94, "hdl_mul": 0.94},
	{"id": "cat",     "name": "紫帽咪咪",   "color": Color(0.68, 0.46, 0.86), "speed": 3, "accel": 5, "handling": 5, "spd_mul": 0.98, "acc_mul": 1.07, "hdl_mul": 1.06},
	{"id": "frog",    "name": "彈跳青蛙",   "color": Color(0.42, 0.78, 0.24), "speed": 3, "accel": 5, "handling": 4, "spd_mul": 0.99, "acc_mul": 1.06, "hdl_mul": 1.03},
	{"id": "rabbit",  "name": "棉花糖兔",   "color": Color(0.96, 0.58, 0.74), "speed": 3, "accel": 4, "handling": 5, "spd_mul": 0.98, "acc_mul": 1.04, "hdl_mul": 1.07},
	{"id": "owl",     "name": "星夜貓頭鷹", "color": Color(0.54, 0.42, 0.78), "speed": 4, "accel": 4, "handling": 4, "spd_mul": 1.02, "acc_mul": 1.00, "hdl_mul": 1.01},
]

const ITEMS := {
	"jelly":  {"name": "彈力果凍", "desc": "往前丟出，打中對手使其打滑", "icon": "res://assets/ui/item_jelly.png",  "color": Color(0.32, 0.84, 0.42)},
	"shield": {"name": "泡泡護盾", "desc": "短暫擋下一次攻擊或碰撞",     "icon": "res://assets/ui/item_shield.png", "color": Color(0.42, 0.86, 0.96)},
	"star":   {"name": "磁吸星星", "desc": "短暫加速且無敵不被撞停",     "icon": "res://assets/ui/item_star.png",   "color": Color(1.00, 0.82, 0.18)},
	"top":    {"name": "旋風陀螺", "desc": "震飛並讓附近對手原地轉圈",   "icon": "res://assets/ui/item_top.png",    "color": Color(0.95, 0.34, 0.34)},
	"smoke":  {"name": "煙霧罐",   "desc": "在身後留濃煙遮蔽並減速後方", "icon": "res://assets/ui/item_smoke.png",  "color": Color(0.62, 0.48, 0.82)},
}

const CUPS := [
	{
		"id": "sweet_cup",
		"name": "童話甜蜜盃",
		"subtitle": "糖果、海港、森林與夜市的奇趣巡迴",
		"color": Color(0.96, 0.46, 0.62),
		"tracks": ["candy_town", "seaside_pier", "forest_canyon", "night_market"],
	},
	{
		"id": "wonder_cup",
		"name": "奇幻冒險盃",
		"subtitle": "雲端、冰雪、熔岩與玩具王國的極速挑戰",
		"color": Color(0.30, 0.66, 0.96),
		"tracks": ["cloud_sky", "snow_park", "volcano_foundry", "toy_castle"],
	},
]

const TRACKS := {
	"candy_town": {
		"id": "candy_town",
		"name": "糖果鎮",
		"subtitle": "餅乾大道與冰淇淋高塔的甜蜜彎道",
		"cup": "sweet_cup",
		"accent": Color(0.96, 0.48, 0.66),
		"bg_color": Color(0.24, 0.65, 0.96),
		"ambient": Color(1.0, 0.95, 0.92),
		"ambient_energy": 0.90,
		"sun_color": Color(1.0, 0.96, 0.88),
		"sun_energy": 1.25,
		"road_tex": "res://assets/road_tex.png",
		"ground_tex": "res://assets/ground_tex.png",
		"pano_tex": "res://assets/bg_pano.png",
		"curb_a": Color(0.94, 0.24, 0.28),
		"curb_b": Color(0.99, 0.98, 0.95),
		"bridge_a": Color(0.88, 0.30, 0.36),
		"bridge_b": Color(0.99, 0.96, 0.92),
		"bridge_under": Color(0.78, 0.56, 0.43),
		"bridge_cap": Color(0.96, 0.56, 0.68),
		"elev_mul": 1.0,
		"is_candy": true,
		"ctrl": [
			Vector2(0, -82), Vector2(54, -84), Vector2(102, -102), Vector2(148, -80),
			Vector2(168, -22), Vector2(142, 38), Vector2(94, 72), Vector2(42, 102),
			Vector2(-18, 108), Vector2(-78, 82), Vector2(-118, 36), Vector2(-128, -24),
			Vector2(-102, -68), Vector2(-52, -80)
		],
	},
	"seaside_pier": {
		"id": "seaside_pier",
		"name": "海邊碼頭",
		"subtitle": "燈塔港灣、木棧拱橋與碧藍海風",
		"cup": "sweet_cup",
		"accent": Color(0.18, 0.64, 0.90),
		"bg_color": Color(0.20, 0.62, 0.92),
		"ambient": Color(0.92, 0.97, 1.0),
		"ambient_energy": 0.95,
		"sun_color": Color(1.0, 0.97, 0.88),
		"sun_energy": 1.30,
		"road_tex": "res://assets/tracks/seaside_pier_road.png",
		"ground_tex": "res://assets/tracks/seaside_pier_ground.png",
		"pano_tex": "res://assets/tracks/seaside_pier_pano.png",
		"curb_a": Color(0.86, 0.34, 0.24),
		"curb_b": Color(0.97, 0.95, 0.90),
		"bridge_a": Color(0.76, 0.56, 0.34),
		"bridge_b": Color(0.64, 0.44, 0.26),
		"bridge_under": Color(0.46, 0.32, 0.20),
		"bridge_cap": Color(0.88, 0.30, 0.26),
		"elev_mul": 0.85,
		"is_candy": false,
		"props": [
			["res://assets/tracks/seaside_pier_prop_0.png", 16.5],
			["res://assets/tracks/seaside_pier_prop_1.png", 11.5],
			["res://assets/tracks/seaside_pier_prop_2.png", 9.0],
			["res://assets/tracks/seaside_pier_prop_3.png", 7.2],
		],
		"ctrl": [
			Vector2(0, -88), Vector2(62, -92), Vector2(120, -68), Vector2(156, -10),
			Vector2(138, 52), Vector2(78, 66), Vector2(36, 108), Vector2(-34, 114),
			Vector2(-88, 72), Vector2(-62, 18), Vector2(-126, -18), Vector2(-122, -74),
			Vector2(-64, -90)
		],
	},
	"forest_canyon": {
		"id": "forest_canyon",
		"name": "森林溪谷",
		"subtitle": "巨型蘑菇林、樹屋小徑與原木拱橋",
		"cup": "sweet_cup",
		"accent": Color(0.32, 0.74, 0.36),
		"bg_color": Color(0.38, 0.76, 0.92),
		"ambient": Color(0.95, 1.0, 0.90),
		"ambient_energy": 0.92,
		"sun_color": Color(1.0, 0.95, 0.82),
		"sun_energy": 1.25,
		"road_tex": "res://assets/tracks/forest_canyon_road.png",
		"ground_tex": "res://assets/tracks/forest_canyon_ground.png",
		"pano_tex": "res://assets/tracks/forest_canyon_pano.png",
		"curb_a": Color(0.46, 0.72, 0.28),
		"curb_b": Color(0.94, 0.88, 0.74),
		"bridge_a": Color(0.62, 0.42, 0.24),
		"bridge_b": Color(0.52, 0.35, 0.19),
		"bridge_under": Color(0.38, 0.26, 0.16),
		"bridge_cap": Color(0.86, 0.30, 0.26),
		"elev_mul": 1.25,
		"is_candy": false,
		"props": [
			["res://assets/tracks/forest_canyon_prop_0.png", 14.5],
			["res://assets/tracks/forest_canyon_prop_1.png", 9.8],
			["res://assets/tracks/forest_canyon_prop_2.png", 12.2],
			["res://assets/tracks/forest_canyon_prop_3.png", 6.8],
		],
		"ctrl": [
			Vector2(0, -84), Vector2(60, -80), Vector2(114, -108), Vector2(162, -62),
			Vector2(152, 10), Vector2(96, 36), Vector2(116, 94), Vector2(46, 118),
			Vector2(-32, 98), Vector2(-94, 110), Vector2(-138, 54), Vector2(-118, -14),
			Vector2(-104, -76), Vector2(-50, -86)
		],
	},
	"night_market": {
		"id": "night_market",
		"name": "夜市霓虹",
		"subtitle": "紅燈籠牌樓、美食攤位與閃爍霓虹夜街",
		"cup": "sweet_cup",
		"accent": Color(0.95, 0.38, 0.56),
		"bg_color": Color(0.10, 0.09, 0.22),
		"ambient": Color(0.92, 0.80, 0.98),
		"ambient_energy": 0.86,
		"sun_color": Color(1.0, 0.84, 0.68),
		"sun_energy": 1.15,
		"road_tex": "res://assets/tracks/night_market_road.png",
		"ground_tex": "res://assets/tracks/night_market_ground.png",
		"pano_tex": "res://assets/tracks/night_market_pano.png",
		"curb_a": Color(0.98, 0.28, 0.42),
		"curb_b": Color(1.00, 0.84, 0.28),
		"bridge_a": Color(0.92, 0.22, 0.26),
		"bridge_b": Color(0.98, 0.78, 0.22),
		"bridge_under": Color(0.32, 0.16, 0.24),
		"bridge_cap": Color(0.24, 0.88, 0.96),
		"elev_mul": 0.70,
		"is_candy": false,
		"props": [
			["res://assets/tracks/night_market_prop_0.png", 11.2],
			["res://assets/tracks/night_market_prop_1.png", 14.5],
			["res://assets/tracks/night_market_prop_2.png", 13.0],
			["res://assets/tracks/night_market_prop_3.png", 10.2],
		],
		"ctrl": [
			Vector2(0, -90), Vector2(72, -90), Vector2(138, -74), Vector2(158, -10),
			Vector2(132, 58), Vector2(68, 86), Vector2(4, 52), Vector2(-62, 92),
			Vector2(-128, 66), Vector2(-144, 0), Vector2(-118, -68), Vector2(-58, -90)
		],
	},
	"cloud_sky": {
		"id": "cloud_sky",
		"name": "雲端天空",
		"subtitle": "彩虹雲橋、熱氣球與漂浮天空城堡",
		"cup": "wonder_cup",
		"accent": Color(0.34, 0.74, 0.98),
		"bg_color": Color(0.32, 0.74, 0.99),
		"ambient": Color(0.96, 0.98, 1.0),
		"ambient_energy": 0.98,
		"sun_color": Color(1.0, 0.98, 0.90),
		"sun_energy": 1.32,
		"road_tex": "res://assets/tracks/cloud_sky_road.png",
		"ground_tex": "res://assets/tracks/cloud_sky_ground.png",
		"pano_tex": "res://assets/tracks/cloud_sky_pano.png",
		"curb_a": Color(0.46, 0.78, 1.00),
		"curb_b": Color(1.00, 0.92, 0.56),
		"bridge_a": Color(0.98, 0.52, 0.72),
		"bridge_b": Color(0.44, 0.84, 0.98),
		"bridge_under": Color(0.98, 0.96, 0.92),
		"bridge_cap": Color(1.00, 0.84, 0.24),
		"elev_mul": 1.35,
		"is_candy": false,
		"props": [
			["res://assets/tracks/cloud_sky_prop_0.png", 15.5],
			["res://assets/tracks/cloud_sky_prop_1.png", 14.5],
			["res://assets/tracks/cloud_sky_prop_2.png", 9.6],
			["res://assets/tracks/cloud_sky_prop_3.png", 10.4],
		],
		"ctrl": [
			Vector2(0, -86), Vector2(64, -96), Vector2(130, -82), Vector2(166, -18),
			Vector2(146, 56), Vector2(80, 96), Vector2(10, 114), Vector2(-64, 96),
			Vector2(-126, 56), Vector2(-148, -14), Vector2(-116, -74), Vector2(-58, -88)
		],
	},
	"snow_park": {
		"id": "snow_park",
		"name": "冰雪樂園",
		"subtitle": "雪人廣場、冰晶拱門與冬日滑雪彎道",
		"cup": "wonder_cup",
		"accent": Color(0.44, 0.82, 0.96),
		"bg_color": Color(0.56, 0.82, 0.98),
		"ambient": Color(0.94, 0.98, 1.0),
		"ambient_energy": 0.96,
		"sun_color": Color(0.98, 0.99, 1.0),
		"sun_energy": 1.25,
		"road_tex": "res://assets/tracks/snow_park_road.png",
		"ground_tex": "res://assets/tracks/snow_park_ground.png",
		"pano_tex": "res://assets/tracks/snow_park_pano.png",
		"curb_a": Color(0.24, 0.64, 0.94),
		"curb_b": Color(0.98, 0.99, 1.00),
		"bridge_a": Color(0.56, 0.86, 0.98),
		"bridge_b": Color(0.95, 0.98, 1.00),
		"bridge_under": Color(0.36, 0.66, 0.88),
		"bridge_cap": Color(0.94, 0.34, 0.38),
		"elev_mul": 1.10,
		"is_candy": false,
		"props": [
			["res://assets/tracks/snow_park_prop_0.png", 10.2],
			["res://assets/tracks/snow_park_prop_1.png", 14.2],
			["res://assets/tracks/snow_park_prop_2.png", 9.6],
			["res://assets/tracks/snow_park_prop_3.png", 11.4],
		],
		"ctrl": [
			Vector2(0, -84), Vector2(58, -88), Vector2(118, -98), Vector2(158, -46),
			Vector2(140, 26), Vector2(88, 52), Vector2(96, 106), Vector2(22, 118),
			Vector2(-48, 92), Vector2(-114, 72), Vector2(-138, 6), Vector2(-108, -64),
			Vector2(-52, -84)
		],
	},
	"volcano_foundry": {
		"id": "volcano_foundry",
		"name": "熔岩工坊",
		"subtitle": "火山鍛造塔、琥珀晶簇與炙熱黑曜石賽道",
		"cup": "wonder_cup",
		"accent": Color(0.96, 0.44, 0.16),
		"bg_color": Color(0.36, 0.18, 0.16),
		"ambient": Color(1.0, 0.84, 0.72),
		"ambient_energy": 0.88,
		"sun_color": Color(1.0, 0.80, 0.56),
		"sun_energy": 1.25,
		"road_tex": "res://assets/tracks/volcano_foundry_road.png",
		"ground_tex": "res://assets/tracks/volcano_foundry_ground.png",
		"pano_tex": "res://assets/tracks/volcano_foundry_pano.png",
		"curb_a": Color(0.98, 0.42, 0.12),
		"curb_b": Color(0.24, 0.22, 0.24),
		"bridge_a": Color(0.36, 0.32, 0.34),
		"bridge_b": Color(0.96, 0.46, 0.14),
		"bridge_under": Color(0.22, 0.18, 0.20),
		"bridge_cap": Color(1.00, 0.68, 0.18),
		"elev_mul": 1.20,
		"is_candy": false,
		"props": [
			["res://assets/tracks/volcano_foundry_prop_0.png", 14.5],
			["res://assets/tracks/volcano_foundry_prop_1.png", 10.6],
			["res://assets/tracks/volcano_foundry_prop_2.png", 13.8],
			["res://assets/tracks/volcano_foundry_prop_3.png", 8.0],
		],
		"ctrl": [
			Vector2(0, -86), Vector2(66, -84), Vector2(128, -96), Vector2(166, -34),
			Vector2(146, 42), Vector2(82, 86), Vector2(20, 62), Vector2(-38, 108),
			Vector2(-108, 86), Vector2(-142, 22), Vector2(-118, -56), Vector2(-60, -84)
		],
	},
	"toy_castle": {
		"id": "toy_castle",
		"name": "玩具城堡",
		"subtitle": "積木高塔、皇家石板道與嘉年華旗幟拱橋",
		"cup": "wonder_cup",
		"accent": Color(0.92, 0.64, 0.18),
		"bg_color": Color(0.28, 0.68, 0.96),
		"ambient": Color(1.0, 0.97, 0.92),
		"ambient_energy": 0.94,
		"sun_color": Color(1.0, 0.96, 0.86),
		"sun_energy": 1.28,
		"road_tex": "res://assets/tracks/toy_castle_road.png",
		"ground_tex": "res://assets/tracks/toy_castle_ground.png",
		"pano_tex": "res://assets/tracks/toy_castle_pano.png",
		"curb_a": Color(0.22, 0.46, 0.88),
		"curb_b": Color(0.98, 0.82, 0.24),
		"bridge_a": Color(0.26, 0.48, 0.86),
		"bridge_b": Color(0.94, 0.30, 0.30),
		"bridge_under": Color(0.84, 0.72, 0.52),
		"bridge_cap": Color(0.98, 0.80, 0.22),
		"elev_mul": 1.05,
		"is_candy": false,
		"props": [
			["res://assets/tracks/toy_castle_prop_0.png", 15.2],
			["res://assets/tracks/toy_castle_prop_1.png", 14.0],
			["res://assets/tracks/toy_castle_prop_2.png", 9.4],
			["res://assets/tracks/toy_castle_prop_3.png", 10.0],
		],
		"ctrl": [
			Vector2(0, -88), Vector2(68, -88), Vector2(132, -72), Vector2(162, -6),
			Vector2(134, 62), Vector2(68, 102), Vector2(-6, 98), Vector2(-78, 102),
			Vector2(-132, 54), Vector2(-138, -22), Vector2(-102, -78), Vector2(-54, -88)
		],
	},
}

# Active session state
var mode := "gp" # "gp", "time_trial", "online"
var selected_racer := "fox"
var selected_cup := "sweet_cup"
var selected_track := "candy_town"
var selected_difficulty := "100cc"

# Grand Prix progression
var gp_race_index := 0
var gp_points := {}
var last_race_results := [] # Array of {id, name, time, is_player, points, rank}
var best_times := {} # track_id -> float

func get_racer(id: String) -> Dictionary:
	for r in RACERS:
		if r["id"] == id:
			return r
	return RACERS[0]

func get_cup(id: String) -> Dictionary:
	for c in CUPS:
		if c["id"] == id:
			return c
	return CUPS[0]

func get_track(id: String) -> Dictionary:
	if TRACKS.has(id):
		return TRACKS[id]
	return TRACKS["candy_town"]

func start_new_gp() -> void:
	gp_race_index = 0
	gp_points.clear()
	for r in RACERS:
		gp_points[r["id"]] = 0
	var cup := get_cup(selected_cup)
	selected_track = cup["tracks"][0]

func advance_gp_race() -> bool:
	var cup := get_cup(selected_cup)
	gp_race_index += 1
	if gp_race_index < cup["tracks"].size():
		selected_track = cup["tracks"][gp_race_index]
		return true
	return false

func record_race_results(results: Array) -> void:
	last_race_results = []
	for i in results.size():
		var entry: Dictionary = results[i]
		var pts: int = CUP_POINTS[min(i, CUP_POINTS.size() - 1)]
		if mode == "gp":
			gp_points[entry["id"]] = int(gp_points.get(entry["id"], 0)) + pts
		var row := {
			"rank": i + 1,
			"id": entry["id"],
			"name": entry["name"],
			"time": entry["time"],
			"is_player": entry["is_player"],
			"is_human": entry.get("is_human", entry["is_player"]),
			"points": pts,
			"total_points": int(gp_points.get(entry["id"], pts)),
		}
		last_race_results.append(row)
		if mode == "time_trial" and entry["is_player"]:
			var prev: float = float(best_times.get(selected_track, 99999.0))
			if entry["time"] < prev:
				best_times[selected_track] = entry["time"]

func roll_item(rank: int) -> String:
	# Lower rank (6-8) gets stronger items (star, top) much more frequently
	var weights: Dictionary
	if rank <= 2:
		weights = {"shield": 34, "smoke": 32, "jelly": 24, "top": 8, "star": 2}
	elif rank <= 5:
		weights = {"jelly": 30, "shield": 20, "top": 22, "smoke": 14, "star": 14}
	else:
		weights = {"star": 42, "top": 30, "jelly": 18, "shield": 7, "smoke": 3}
	var total := 0
	for k in weights:
		total += int(weights[k])
	var r := randi() % total
	var acc := 0
	for k in weights:
		acc += int(weights[k])
		if r < acc:
			return k
	return "jelly"

static func fmt_time(sec: float) -> String:
	var m := int(sec) / 60
	var s := int(sec) % 60
	var h := int(fmod(sec, 1.0) * 100.0)
	return "%d:%02d.%02d" % [m, s, h]
