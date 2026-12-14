shader_type spatial;
// Prevent the quad from being affected by lighting and fog. This also improves performance.

render_mode unshaded, fog_disabled, depth_test_disabled;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

uniform vec2 gamma;
uniform sampler2D color_pallete : filter_nearest;
uniform sampler2D dither_texture : repeat_enable, filter_nearest;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

uniform int u_bit_depth;
uniform float u_contrast;
uniform float u_offset;
uniform int u_dither_size;

uniform float edge_threshold: hint_range(0.0001, 1.0, 0.01) = .001;
uniform vec3 line_color: source_color = vec3(0.4);
uniform vec3 background_color: source_color = vec3(0.9);
uniform float depth_noise_scale = 1e-9;

uniform float line_width : hint_range(1.0, 16.0, 1.0) = 16.0;

vec3 dither(vec2 uv, float lum) {
	vec2 screen_size = vec2(textureSize(screen_texture, 0)) / float(u_dither_size);
	vec2 screen_sample_uv = floor(uv * screen_size) / screen_size;
	vec3 screen_col = texture(screen_texture, screen_sample_uv).rgb;
	
	float contrast = u_contrast;
	lum = (lum - 0.5 + u_offset) * contrast + 0.5;
	lum = clamp(lum, 0.0, 1.0);

	// reduce luminosity bit depth to give a more banded visual if desired
	float bits = float(u_bit_depth);
	lum = floor(lum * bits) / bits;

	// to support multicolour palettes, we want to dither between the two colours on the palette
	// which are adjacent to the current pixel luminosity.
	// to do this, we need to determine which 'band' lum falls into, calculate the upper and lower
	// bound of that band, then later we will use the dither texture to pick either the upper or 
	// lower colour.

	// get the palette texture size mapped so it is 1px high (so the x value however many colour bands there are)
	ivec2 col_size = textureSize(color_pallete, 0);
	col_size /= col_size.y;

	float col_x = float(col_size.x) - 1.0; // colour boundaries is 1 less than the number of colour bands
	float col_texel_size = 1.0 / col_x; // the size of one colour boundary

	lum = max(lum - 0.00001, 0.0); // makes sure our floor calculation below behaves when lum == 1.0
	float lum_lower = floor(lum * col_x) * col_texel_size;
	float lum_upper = (floor(lum * col_x) + 1.0) * col_texel_size;
	float lum_scaled = lum * col_x - floor(lum * col_x); // calculates where lum lies between the upper and lower bound

	// map the dither texture onto the screen. there are better ways of doing this that makes the dither pattern 'stick'
	// with objects in the 3D world, instead of being mapped onto the screen. see lucas pope's details posts on how he 
	// achieved this in Obra Dinn: https://forums.tigsource.com/index.php?topic=40832.msg1363742#msg1363742
	ivec2 noise_size = textureSize(dither_texture, 0);
	vec2 inv_noise_size = vec2(1.0 / float(noise_size.x), 1.0 / float(noise_size.y));
	vec2 noise_uv = uv * inv_noise_size * vec2(float(screen_size.x), float(screen_size.y));
	float threshold = texture(dither_texture, noise_uv).r;

	// adjust the dither slightly so min and max aren't quite at 0.0 and 1.0
	// otherwise we wouldn't get fullly dark and fully light dither patterns at lum 0.0 and 1.0
	threshold = threshold * 0.99 + 0.005;

	// the lower lum_scaled is, the fewer pixels will be below the dither threshold, and thus will use the lower bound colour,
	// and vice-versa
	float ramp_val = lum_scaled < threshold ? 0.0f : 1.0f;
	// sample at the lower bound colour if ramp_val is 0.0, upper bound colour if 1.0
	float col_sample = mix(lum_lower, lum_upper, ramp_val);
	vec3 final_col = texture(color_pallete, vec2(col_sample, 0.5)).rgb;

	return final_col;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float noise(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 45.164))) * 43758.5453);
}

vec3 rgb2hsv(vec3 c)
{
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));

	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c)
{
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

float luminance(vec3 rgb) {
	return dot(rgb, vec3(0.2126, 0.7152, 0.0722));
}

float inverse_lerp(float a, float b, float v) { 
	return (v - a) / (b - a); 
}

float remap(float smin, float smax, float tmin, float tmax, float v) {
	return mix(tmin, tmax, inverse_lerp(smin, smax, v));
}

float pow_in(float t, float k) {
	return pow(t, k);
}

float pow_out(float t, float k) {
	return 1.0 - pow(1.0 - t, k);
}

float pow_in_out(float t, float k) {
	return t < 0.5
		? 0.5 * pow(2.0 * t, k)
		: 1.0 - 0.5 * pow(2.0 - 2.0 * t, k);
}

float pow_out_in(float t, float k) {
	return t < 0.5
		? 0.5 * (1.0 - pow(1.0 - 2.0 * t, k))
		: 0.5 + 0.5 * pow(2.0 * t - 1.0, k);
}

float remap_pow_in(float smin, float smax, float tmin, float tmax, float k, float v) {
	float t = clamp(inverse_lerp(smin, smax, v), 0.0, 1.0);
	return mix(tmin, tmax, pow_in(t, k));
}

float remap_pow_out(float smin, float smax, float tmin, float tmax, float k, float v) {
	float t = clamp(inverse_lerp(smin, smax, v), 0.0, 1.0);
	return mix(tmin, tmax, pow_out(t, k));
}

float remap_pow_in_out(float smin, float smax, float tmin, float tmax, float k, float v) {
	float t = clamp(inverse_lerp(smin, smax, v), 0.0, 1.0);
	return mix(tmin, tmax, pow_in_out(t, k));
}

float remap_pow_out_in(float smin, float smax, float tmin, float tmax, float k, float v) {
	float t = clamp(inverse_lerp(smin, smax, v), 0.0, 1.0);
	return mix(tmin, tmax, pow_out_in(t, k));
}

float collinearity(vec3 a, vec3 b, vec3 c) {
	vec3 d = c - a;
	vec3 e = b - a;
	float de = dot(d, e);
	float denom = dot(d, d) * dot(e, e);
	return denom > 0.0 ? (de * de) / denom : 1.0;
}

const bool COMPATIBILITY = true;

vec4 view_position(vec2 uv, mat4 inv_proj) {
	float depth = texture(depth_texture, uv).x;
	if (COMPATIBILITY) depth = depth * 2.0 - 1.0;
	vec4 view = inv_proj * vec4(uv * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	return view;
}

vec3 world_position(vec2 uv, mat4 inv_proj, mat4 inv_view) {
	return (inv_view * vec4(view_position(uv, inv_proj).xyz, 1.0)).xyz;
}

float line_deviation(vec2 screen_uv, vec2 pixel_size, mat4 inv_proj) {
	vec3 p[9];
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 offset = pixel_size * vec2(float(x), float(y));
			p[3 * (x + 1) + (y + 1)] = view_position(screen_uv + offset, inv_proj).rgb;
		}
	}
 
	float flatness = 0.0; // 6.0 when all 3 rows and 3 columns are perfectly straight
	for (int i = 0; i < 3; i++) {
		flatness += collinearity(p[i], p[3 + i], p[6 + i]);             // horizontal rows
		flatness += collinearity(p[3 * i], p[3 * i + 1], p[3 * i + 2]); // vertical columns
	}
	return 6.0 - flatness;
}

float camera_near(mat4 inv_proj) {
	vec4 p = inv_proj * vec4(0.0, 0.0, COMPATIBILITY ? -1.0 : 1.0, 1.0);
	return -p.z / p.w;
}

float camera_far(mat4 inv_proj) {
	vec4 p = inv_proj * vec4(0.0, 0.0, COMPATIBILITY ? 1.0 : 0.0, 1.0);
	return -p.z / p.w;
}

float rand(vec2 co){
	return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}

float uv_random(vec2 uv) {
	return rand(uv);
}

float tf(float scale) {
	return TIME / scale;
}

vec3 camera_position(mat4 inv_view) {
	return inv_view[3].xyz;
}

float line_mask(vec2 screen_uv, vec2 pixel_size, mat4 inv_proj, mat4 inv_view) {
	vec3 camera_position = camera_position(inv_view);
	vec3 wp = world_position(screen_uv, inv_proj, inv_view);
	float distance_to_camera = length(wp - camera_position);
	
	vec2 sample_step = pixel_size * line_width;

	float depth_position = texture(depth_texture, screen_uv).r;
	vec2 offset = vec2(0.0, cos((wp.x + tf(10.)) * 1.0) * 0.1);
	offset = round(offset / pixel_size) * pixel_size;

	vec2 uv = screen_uv + offset;

	if (any(lessThan(uv, sample_step)) || any(greaterThan(uv, 1.0 - sample_step))) {
		return 0.0;
	}

	//float d = -view_position(uv, inv_proj).z;
	//float r = d / camera_near(inv_proj);
	float threshold = edge_threshold;// + depth_noise_scale * r * r;
	return line_deviation(uv, sample_step, inv_proj) > threshold ? 1.0 : 0.0;
}

//float to(float value, float source_minimum, float source_maximum, float target_minimum, float target_maximum) {
//	float bias = (value - source_minimum) / (source_maximum - source_minimum);
//	float result = bias * (target_maximum - target_minimum) + target_minimum;
//	return result;
//}

void light() {
}

vec3 cross_hatch(vec3 world_position) { 
	return vec3(0);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	
	float linear_depth = -view.z;
	
	vec4 world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 wp = world.xyz / world.w;

	
	vec2 pixel_size = 1.0 / vec2(textureSize(depth_texture, 0));

	ALPHA = 1.;
	
	vec3 color;
	
	color = textureLod(screen_texture, SCREEN_UV, 0.0).rgb;
	//color *= dither(UV, luminance(color));

	float mask = line_mask(SCREEN_UV, pixel_size, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX); 
	
	color = mix(color, vec3(1.), mask);
	
	ALBEDO = color;
}
