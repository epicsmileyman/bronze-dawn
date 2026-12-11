extends CanvasLayer
## Post-processing over the world (not the menus), by the "Post-processing" quality:
##   Low:    film-style colour grading (a gentle S-curve, warm highlights, cool shadows)
##   Medium: + glow (bloom) around bright things: fire, snow, sunlit sand, water
##   High:   + a tilt-shift blur at the top and bottom of the screen (the "miniature model" look),
##           and a wider, softer glow
## plus the player's contrast / saturation / vignette. Switched off entirely (no cost) when Off and
## those are at their defaults.

var rect: ColorRect
var mat: ShaderMaterial

const SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float contrast = 1.0;
uniform float saturation = 1.0;
uniform float vignette = 0.0;
uniform float grade = 0.0;
uniform float bloom = 0.0;
uniform float bloom_radius = 6.0;
uniform float tilt = 0.0;

vec3 bright(vec3 c) {
	float l = max(c.r, max(c.g, c.b));
	return c * smoothstep(0.84, 1.0, l);
}

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	// tilt-shift: blur grows toward the top and bottom edges
	if (tilt > 0.0) {
		float amt = smoothstep(0.22, 0.5, abs(SCREEN_UV.y - 0.55)) * tilt;
		if (amt > 0.01) {
			vec3 acc = c;
			float r = 3.5 * amt;
			for (int i = 0; i < 8; i++) {
				float a = float(i) * 0.785398;
				vec2 o = vec2(cos(a), sin(a)) * px * r;
				acc += texture(screen_tex, SCREEN_UV + o).rgb + texture(screen_tex, SCREEN_UV + o * 2.0).rgb;
			}
			c = acc / 17.0;
		}
	}
	// glow: the bright parts of the picture around this pixel, spread out and added back
	if (bloom > 0.0) {
		vec3 b = vec3(0.0);
		for (int i = 0; i < 12; i++) {
			float a = float(i) * 0.5236;
			vec2 o = vec2(cos(a), sin(a)) * px;
			b += bright(texture(screen_tex, SCREEN_UV + o * bloom_radius).rgb);
			b += bright(texture(screen_tex, SCREEN_UV + o * bloom_radius * 2.2).rgb) * 0.6;
		}
		c += b / 19.2 * bloom;
	}
	// colour grading
	if (grade > 0.0) {
		vec3 s = c * c * (3.0 - 2.0 * c);
		c = mix(c, s, 0.35 * grade);
		float l = dot(c, vec3(0.299, 0.587, 0.114));
		c += (vec3(0.035, 0.012, -0.03) * l - vec3(0.012, 0.0, -0.018) * (1.0 - l)) * grade;
	}
	c = (c - 0.5) * contrast + 0.5;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(lum), c, saturation);
	vec2 d = (SCREEN_UV - 0.5) * vec2(1.0, 0.75);
	c *= 1.0 - vignette * smoothstep(0.25, 0.62, length(d));
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
"""


func _ready() -> void:
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	mat = ShaderMaterial.new()
	mat.shader = sh
	rect.material = mat
	add_child(rect)
	Settings.changed.connect(_apply)
	_apply()


func _apply() -> void:
	var q := int(Settings.get_v("post_quality"))
	var c := float(Settings.get_v("contrast"))
	var s := float(Settings.get_v("saturation"))
	var v := 0.55 if Settings.get_v("vignette") else 0.0
	mat.set_shader_parameter("contrast", c)
	mat.set_shader_parameter("saturation", s)
	mat.set_shader_parameter("vignette", v)
	mat.set_shader_parameter("grade", 1.0 if q >= 1 else 0.0)
	mat.set_shader_parameter("bloom", [0.0, 0.0, 0.45, 0.6][clampi(q, 0, 3)])
	mat.set_shader_parameter("bloom_radius", 9.0 if q >= 3 else 6.0)
	mat.set_shader_parameter("tilt", 1.0 if q >= 3 else 0.0)
	rect.visible = q > 0 or absf(c - 1.0) > 0.001 or absf(s - 1.0) > 0.001 or v > 0.0
