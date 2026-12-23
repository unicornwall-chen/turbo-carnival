shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;
// 車手看板動態：輪胎胎紋滾動、車手隨離心力擺動、車身側傾與壓縮
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 rect = vec4(0.0, 0.0, 1.0, 1.0);   // 去除透明邊後的貼圖範圍
uniform vec4 tint = vec4(1.0);
uniform float wheel_top = 0.7;   // 後輪上緣（0 上、1 下）
uniform float wheels = 1.0;
uniform float flip = 0.0;
uniform float spin = 0.0;
uniform float lean = 0.0;
uniform float bob = 0.0;
uniform float roll = 0.0;
uniform float yaw = 0.0;
uniform float squash = 0.0;
const float M = 0.16;

void vertex() {
	vec3 bz = normalize(vec3(INV_VIEW_MATRIX[2].x, 0.0, INV_VIEW_MATRIX[2].z));
	vec3 bx = normalize(cross(vec3(0.0, 1.0, 0.0), bz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(bx, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(bz, 0.0), MODEL_MATRIX[3]);
	vec2 p = VERTEX.xy;
	p.y *= 1.0 - squash;
	p.x *= (1.0 + squash * 0.6) * (1.0 - abs(yaw) * 0.35);
	p.y += p.x * yaw * 0.30;
	float c = cos(roll), s = sin(roll);
	VERTEX.xy = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

void fragment() {
	vec2 q = UV * (1.0 + 2.0 * M) - M;
	float up = 1.0 - q.y;
	float k = clamp((up - 0.30) / 0.70, 0.0, 1.2);
	q.x -= lean * k * k;
	q.y += bob * smoothstep(0.25, 0.9, up);
	if (flip > 0.5) q.x = 1.0 - q.x;
	vec4 c = texture(tex, rect.xy + clamp(q, vec2(0.0), vec2(1.0)) * rect.zw);
	float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
	if (wheels > 0.5 && q.y > wheel_top && min(q.x, 1.0 - q.x) < 0.28) {
		float r = (1.0 - wheel_top) * 0.5;
		float th = asin(clamp((q.y - wheel_top - r) / r, -0.98, 0.98));
		float s = smoothstep(-0.35, 0.35, sin(th * 6.0 + spin));
		float mx = max(c.r, max(c.g, c.b)), mn = min(c.r, min(c.g, c.b));
		float rubber = (1.0 - smoothstep(0.10, 0.20, mx)) * (1.0 - smoothstep(0.03, 0.08, mx - mn));
		c.rgb = mix(c.rgb, c.rgb * mix(0.35, 2.1, s) + vec3(0.012) * s, rubber);
	}
	ALBEDO = c.rgb * tint.rgb;
	ALPHA = c.a * inside * tint.a;
}
