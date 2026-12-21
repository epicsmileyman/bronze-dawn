extends Node2D
## The fish, right over the water: under the roads, the scenery and everything standing (a shoal drawn in
## the sorted pass lay over bridges and swam onto the banks). The game's _draw() writes the shoals straight
## into this node's canvas item each frame (game_static.gd _draw_fish: clear() first), so they are never a
## frame behind the view; the shader leaves out what falls on dry land (the shore of ground.gd's shader).

const SHADER := """
shader_type canvas_item;
uniform sampler2D map_tex : filter_nearest;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform float n_tiles = 64.0;
uniform vec2 view_rot = vec2(1.0, 0.0);
varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

float wet(ivec2 c) {
	c = clamp(c, ivec2(0), ivec2(int(n_tiles) - 1));
	return int(texelFetch(map_tex, c, 0).r * 255.0 + 0.5) == 3 ? 1.0 : 0.0;
}

void fragment() {
	vec2 w = floor(wpos / 2.0) * 2.0 + 1.0;
	vec2 tc = vec2((w.x / HALF_W + w.y / HALF_H) * 0.5, (w.y / HALF_H - w.x / HALF_W) * 0.5) - vec2(n_tiles * 0.5);
	vec2 t = vec2(n_tiles * 0.5) + vec2(tc.x * view_rot.x + tc.y * view_rot.y, -tc.x * view_rot.y + tc.y * view_rot.x);
	vec2 q = t - 0.5;
	ivec2 c = ivec2(floor(q));
	vec2 f = q - floor(q);
	f = f * f * (3.0 - 2.0 * f);
	float wf = mix(mix(wet(c), wet(c + ivec2(1, 0)), f.x), mix(wet(c + ivec2(0, 1)), wet(c + ivec2(1, 1)), f.x), f.y);
	if (wf + (texture(noise_tex, t * 0.47 + vec2(0.13, 0.29)).r - 0.5) * 0.10 < 0.5) {
		discard;
	}
}
"""

var _va := INF


func setup(game) -> void:
	show_behind_parent = true
	var sh := Shader.new()
	sh.code = SHADER.replace("HALF_W", "%.1f" % float(game.HALF_W)).replace("HALF_H", "%.1f" % float(game.HALF_H))
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var gm: ShaderMaterial = game.ground.material
	for k in ["map_tex", "noise_tex", "n_tiles"]:
		mat.set_shader_parameter(k, gm.get_shader_parameter(k))
	material = mat


## Last frame's shoals off, the view angle of the moment to the shader.
func clear(va: float) -> void:
	RenderingServer.canvas_item_clear(get_canvas_item())
	if va != _va:
		_va = va
		(material as ShaderMaterial).set_shader_parameter("view_rot", Vector2(cos(va), sin(va)))
