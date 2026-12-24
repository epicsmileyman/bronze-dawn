# Sound credits

## Work, combat, interface sounds and ambience (`tools/audio/sfx.py`)

All cut from real recordings that are CC0 / public domain. No credit is required; thank you all the same.
`tools/audio/sfx.py` names the exact recordings behind each sound.

| Used for | Recordings | Author | Licence | Taken from |
|---|---|---|---|---|
| chop, mine, hammer, farm, melee, melee2, death, destroyed, splash, ui_* | "100 CC0 metal and wood SFX", "100 CC0 SFX 2", "75 CC0 breaking / falling / hit SFX", "80 CC0 RPG SFX", "25 CC0 mud SFX", "40 CC0 water / splash / slime SFX" | rubberduck (OpenGameArt) | CC0 1.0 | github.com/lavenderdotpet/CC0-Public-Domain-Sounds (LICENSE: CC0 1.0) |
| melee, melee2 | Impact Sounds 1.0 | Kenney (kenney.nl) | CC0 1.0 | same, `kenney_impactsounds/License.txt` |
| chop, farm, melee2, arrow, death, ui_command | RPG Audio | Kenney (kenney.nl) | CC0 1.0 | same, `kenney_rpgaudio/License.txt` |
| arrow (the breath) | Micro Pack - Organic Wooshes | Ben Burnes (abstractionmusic.com) | CC0 | same, the pack's `_README.txt` |
| arrow (the string) | VSCO 2 Community Edition, cello section pizzicato | Versilian Studios / Sam Gossner | CC0 1.0 | github.com/sgossner/VSCO-2-CE |
| amb_day (birds) | "Forest quiet atmosphere with some birds", freesound.org/s/414098 | felix.blume | CC0 | github.com/funcoder/omarchy-ambient (CREDITS.md) |
| amb_day, amb_desert, amb_winter | "Wind on bushes with muffled gust of wind, twig branch, close to desert ground", freesound.org/s/711106 | felix.blume | CC0 | same |
| amb_water | "Crashing Waves - Pacific Ocean", freesound.org/s/817075 | SecureSubset | CC0 | same |
| amb_winter | "Wind", freesound.org/s/217506 | felix.blume | CC0 | github.com/rafaelmardojai/blanket (SOUNDS_LICENSING.md) |

## Battle music and jingles
Files: music_battle_1..3, victory, defeat, alert, housing, research_done, trained_1..3, build_done_1..3.
Our own melodies, rendered by tools/audio/battle.py and battle_jingles.py from these recordings:
- VSCO 2 Community Edition (Versilian Studios, Sam Gossner and others), https://github.com/sgossner/VSCO-2-CE, CC0 1.0:
  horn, celli, violas, double bass, harp, plucked strings, clarinet, marimba, log drum, kettledrums, hand drums.
- FluidR3 GM soundfont (Frank Wen), MIT licence: guitar (as oud), English horn (as duduk), choir.

# Where the music and sounds come from

## Calm music and menu theme (`music_calm_*`, `music_menu_*`)

Composed for Bronze Dawn; every melody is our own. Made by `tools/audio/calm.py`. The instruments are:

- **VSCO 2 Community Edition** (Versilian Studios), CC0 1.0 (public domain), https://github.com/sgossner/VSCO-2-CE :
  harp, flute (also the reed flute), clarinet, violins, violas, cellos, double bass, plucked strings (the lyre),
  hand drums.
- **FluidR3 GM** (copyright 2000-2002, 2008 Frank Wen; 2008 Toby Smithe), MIT licence, the Debian package `fluid-soundfont-gm`: nylon guitar (the oud),
  dulcimer, English horn (the low reed), voices.

The room is generated noise. The sample libraries themselves are not in this repository.
