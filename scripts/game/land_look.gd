extends RefCounted
## How the land looks on each map type: the ground's colours (scripts/game/ground.gd), its one feature
## (silt, cracked clay, hollows, damp banks, scree) and its scenery (_build_decor in game_fx.gd). One table
## to tune. Looks only: the simulation never reads any of this.

## Ground, per map type (missing keys: DEFAULT):
##   grass    five shades, dry (0) to lush (4); fleck: the light blades in it
##   sand, dirt, grit (dark and light specks in dirt), water (multiplies the water and its foam)
##   bank     [colour, how much 0-1]: silt, mud or moss along the water, over whatever ground is there
##   hollow   [shift, swing]: moves the grass between dry and lush in big soft patches
##   ripple   wind ripples on sand 0-1; crack: dry clay's cracks in the dirt 0-1
##   scree    [colour, how much]: broken stone round the peaks; tuft: soft clumps in the grass 0-1
const DEFAULT := {
	"grass": [Color(0.80, 0.72, 0.44), Color(0.70, 0.70, 0.36), Color(0.56, 0.66, 0.29), Color(0.43, 0.60, 0.24), Color(0.33, 0.52, 0.21)],
	"fleck": Color(0.86, 0.88, 0.52), "sand": Color(0.86, 0.74, 0.53),
	"dirt": Color(0.68, 0.54, 0.38), "grit": [Color(0.52, 0.40, 0.28), Color(0.80, 0.70, 0.56)],
	"water": Color(1, 1, 1), "bank": [Color(0.45, 0.35, 0.24), 0.0], "hollow": [0.0, 0.0],
	"ripple": 0.0, "crack": 0.0, "scree": [Color(0.66, 0.61, 0.54), 0.0], "tuft": 0.0,
}
const GROUND := {
	"river": {        # the green valley, black silt along the river
		"grass": [Color(0.77, 0.72, 0.41), Color(0.65, 0.70, 0.33), Color(0.50, 0.65, 0.27), Color(0.37, 0.58, 0.23), Color(0.28, 0.50, 0.20)],
		"sand": Color(0.83, 0.72, 0.52), "dirt": Color(0.61, 0.48, 0.34), "grit": [Color(0.46, 0.35, 0.25), Color(0.74, 0.63, 0.48)],
		"water": Color(0.98, 1.02, 0.95), "bank": [Color(0.43, 0.34, 0.23), 0.85], "hollow": [0.10, 0.5]},
	"desert": {       # red-gold sand, ripples, pale cracked clay
		"grass": [Color(0.83, 0.68, 0.41), Color(0.73, 0.67, 0.35), Color(0.59, 0.65, 0.30), Color(0.45, 0.60, 0.26), Color(0.35, 0.53, 0.22)],
		"sand": Color(0.877, 0.723, 0.508), "dirt": Color(0.79, 0.62, 0.45), "grit": [Color(0.64, 0.47, 0.33), Color(0.88, 0.75, 0.58)],
		"water": Color(0.95, 1.08, 1.03), "ripple": 1.0, "crack": 1.0},
	"plains": {       # a golden steppe with greener hollows
		"grass": [Color(0.85, 0.75, 0.47), Color(0.79, 0.72, 0.41), Color(0.69, 0.69, 0.34), Color(0.55, 0.64, 0.27), Color(0.40, 0.56, 0.22)],
		"fleck": Color(0.95, 0.88, 0.56), "sand": Color(0.87, 0.76, 0.53), "hollow": [-0.75, 1.9], "tuft": 0.6},
	"lakes": {        # cool, damp and mossy
		"grass": [Color(0.66, 0.69, 0.42), Color(0.56, 0.66, 0.37), Color(0.45, 0.60, 0.31), Color(0.36, 0.55, 0.27), Color(0.29, 0.48, 0.24)],
		"fleck": Color(0.72, 0.84, 0.54), "sand": Color(0.77, 0.70, 0.54), "dirt": Color(0.55, 0.45, 0.33), "grit": [Color(0.41, 0.33, 0.24), Color(0.67, 0.59, 0.46)],
		"water": Color(0.88, 0.96, 1.0), "bank": [Color(0.27, 0.36, 0.20), 0.8], "hollow": [0.25, 0.8], "tuft": 0.8},
	"mountains": {    # grey-green heights, broken stone round the peaks
		"grass": [Color(0.70, 0.68, 0.49), Color(0.60, 0.63, 0.43), Color(0.50, 0.59, 0.38), Color(0.41, 0.54, 0.34), Color(0.33, 0.47, 0.30)],
		"fleck": Color(0.78, 0.80, 0.60), "sand": Color(0.76, 0.69, 0.56), "dirt": Color(0.61, 0.53, 0.44), "grit": [Color(0.45, 0.38, 0.32), Color(0.75, 0.69, 0.60)],
		"water": Color(1.0, 1.10, 1.06), "hollow": [0.0, 0.6], "scree": [Color(0.64, 0.58, 0.50), 1.0]},
}


static var plain := false      # (tests: every map in the DEFAULT colours, for pictures compared pixel by pixel)
static func ground(map_type: String, key: String):
	if plain:
		return DEFAULT[key]
	return GROUND.get(map_type, {}).get(key, DEFAULT[key])


## The minimap's (and the lobby preview's) colour of a kind of ground, moved the way the ground itself is.
static func map_tone(map_type: String, kind: int, c: Color) -> Color:
	if kind == 3:
		return c * (ground(map_type, "water") as Color)
	var a: Color = ground(map_type, "grass")[2] if kind == 0 else ground(map_type, "sand" if kind == 1 else "dirt")
	var b: Color = DEFAULT["grass"][2] if kind == 0 else DEFAULT["sand" if kind == 1 else "dirt"]
	return Color(minf(c.r * a.r / b.r, 1.0), minf(c.g * a.g / b.g, 1.0), minf(c.b * a.b / b.b, 1.0))
