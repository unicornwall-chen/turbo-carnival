extends RefCounted
class_name QRGenerator

# Compact pure-GDScript QR Code generator (Version 2-5, ECC Level L, Byte mode up to 106 bytes)
# Works identically in native Godot and Web exports!

const MAX_BYTES := 106
# 版本 2～5（皆為單一區塊、單一校正圖形）：[邊長, 資料碼字, 糾錯碼字]
const VERSIONS := [[25, 34, 10], [29, 55, 15], [33, 80, 20], [37, 108, 26]]

static func _gf_mul(a: int, b: int) -> int:
	var res := 0
	var x := a
	var y := b
	while y > 0:
		if (y & 1) != 0:
			res ^= x
		x <<= 1
		if (x & 0x100) != 0:
			x ^= 0x11d
		y >>= 1
	return res

static func _rs_ecc(data: PackedByteArray, ecc_len: int) -> PackedByteArray:
	var gen := PackedByteArray([1])
	var root := 1
	for i in ecc_len:
		var next := PackedByteArray()
		next.resize(gen.size() + 1)
		next.fill(0)
		for j in gen.size():
			next[j] ^= gen[j]
			next[j + 1] ^= _gf_mul(gen[j], root)
		gen = next
		root = _gf_mul(root, 2)
	var rem := PackedByteArray()
	rem.resize(ecc_len)
	rem.fill(0)
	for b in data:
		var factor: int = int(b) ^ int(rem[0])
		for j in ecc_len - 1:
			rem[j] = rem[j + 1] ^ _gf_mul(gen[j + 1], factor)
		rem[ecc_len - 1] = _gf_mul(gen[ecc_len], factor)
	return rem

static func generate_texture(text: String, pixel_scale := 8) -> ImageTexture:
	var raw := text.to_utf8_buffer()
	if raw.size() > MAX_BYTES:
		push_error("QR 內容過長")
		raw = raw.slice(0, MAX_BYTES)
	var ver: Array = VERSIONS[0]
	for v_i in VERSIONS:
		ver = v_i
		if raw.size() + 2 <= int(v_i[1]):
			break
	var SIZE: int = ver[0]
	var DATA_CODEWORDS: int = ver[1]
	var ECC_CODEWORDS: int = ver[2]
	# Build bit stream: Mode=0100 (byte), count (8 bits), data, terminator, padding
	var bits: Array[int] = [0, 1, 0, 0]
	for b_i in range(7, -1, -1):
		bits.append((raw.size() >> b_i) & 1)
	for byte_v in raw:
		for b_i in range(7, -1, -1):
			bits.append((byte_v >> b_i) & 1)
	for _k in 4:
		if bits.size() < DATA_CODEWORDS * 8:
			bits.append(0)
	while bits.size() % 8 != 0:
		bits.append(0)
	var data := PackedByteArray()
	for i in range(0, bits.size(), 8):
		var v := 0
		for j in 8:
			v = (v << 1) | bits[i + j]
		data.append(v)
	var pad_bytes := [0xEC, 0x11]
	var pi := 0
	while data.size() < DATA_CODEWORDS:
		data.append(pad_bytes[pi % 2])
		pi += 1
	var ecc := _rs_ecc(data, ECC_CODEWORDS)
	var all_bytes := PackedByteArray()
	all_bytes.append_array(data)
	all_bytes.append_array(ecc)

	var mat := []
	var is_func := []
	for y in SIZE:
		var r := []; r.resize(SIZE); r.fill(0)
		var f := []; f.resize(SIZE); f.fill(false)
		mat.append(r); is_func.append(f)

	# Finder patterns (3 corners)
	for pos in [Vector2i(0, 0), Vector2i(SIZE - 7, 0), Vector2i(0, SIZE - 7)]:
		for dy in range(-1, 8):
			for dx in range(-1, 8):
				var xx: int = pos.x + dx
				var yy: int = pos.y + dy
				if xx < 0 or yy < 0 or xx >= SIZE or yy >= SIZE:
					continue
				var dark := false
				if dx >= 0 and dx <= 6 and dy >= 0 and dy <= 6:
					if dx == 0 or dx == 6 or dy == 0 or dy == 6 or (dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4):
						dark = true
				mat[yy][xx] = 1 if dark else 0
				is_func[yy][xx] = true

	# Alignment pattern (single, near the bottom-right corner)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var xx := SIZE - 7 + dx
			var yy := SIZE - 7 + dy
			var dark: bool = (abs(dx) == 2 or abs(dy) == 2 or (dx == 0 and dy == 0))
			mat[yy][xx] = 1 if dark else 0
			is_func[yy][xx] = true

	# Timing patterns
	for i in range(8, SIZE - 8):
		var d := 1 if (i % 2 == 0) else 0
		mat[6][i] = d; is_func[6][i] = true
		mat[i][6] = d; is_func[i][6] = true

	# Dark module + reserve format info
	mat[SIZE - 8][8] = 1; is_func[SIZE - 8][8] = true
	for i in 9:
		if i != 6:
			is_func[8][i] = true
			is_func[i][8] = true
	for i in 8:
		is_func[8][SIZE - 1 - i] = true
		is_func[SIZE - 1 - i][8] = true

	# Place data bits in zigzag + mask 0 ((r + c) % 2 == 0)
	var bit_idx := 0
	var total_bits := all_bytes.size() * 8
	var col := SIZE - 1
	var upward := true
	while col > 0:
		if col == 6:
			col -= 1
		for step in SIZE:
			var row := (SIZE - 1 - step) if upward else step
			for dx in [0, -1]:
				var c: int = col + int(dx)
				if not is_func[row][c]:
					var bit := 0
					if bit_idx < total_bits:
						bit = (all_bytes[bit_idx >> 3] >> (7 - (bit_idx & 7))) & 1
						bit_idx += 1
					if ((row + c) % 2) == 0:
						bit ^= 1
					mat[row][c] = bit
		upward = not upward
		col -= 2

	# Format bits for ECC Level L (01) + Mask 0 (000) -> 01000 -> BCH+XOR = 0x77C4 (111011111000100)
	var fmt := 0x77C4
	var coords_a := [
		Vector2i(8,0),Vector2i(8,1),Vector2i(8,2),Vector2i(8,3),Vector2i(8,4),Vector2i(8,5),Vector2i(8,7),Vector2i(8,8),
		Vector2i(7,8),Vector2i(5,8),Vector2i(4,8),Vector2i(3,8),Vector2i(2,8),Vector2i(1,8),Vector2i(0,8)
	]
	var coords_b := [
		Vector2i(SIZE-1,8),Vector2i(SIZE-2,8),Vector2i(SIZE-3,8),Vector2i(SIZE-4,8),Vector2i(SIZE-5,8),Vector2i(SIZE-6,8),Vector2i(SIZE-7,8),
		Vector2i(8,SIZE-8),Vector2i(8,SIZE-7),Vector2i(8,SIZE-6),Vector2i(8,SIZE-5),Vector2i(8,SIZE-4),Vector2i(8,SIZE-3),Vector2i(8,SIZE-2),Vector2i(8,SIZE-1)
	]
	for i in 15:
		var b := (fmt >> i) & 1
		var ca: Vector2i = coords_a[i]
		var cb: Vector2i = coords_b[i]
		mat[ca.y][ca.x] = b
		mat[cb.y][cb.x] = b

	var margin := 2
	var full := (SIZE + margin * 2) * pixel_scale
	var img := Image.create(full, full, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var dark_col := Color(0.12, 0.14, 0.22)
	for y in SIZE:
		for x in SIZE:
			if mat[y][x] == 1:
				img.fill_rect(Rect2i((x + margin) * pixel_scale, (y + margin) * pixel_scale, pixel_scale, pixel_scale), dark_col)
	return ImageTexture.create_from_image(img)
