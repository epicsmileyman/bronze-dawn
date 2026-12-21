#!/bin/sh
# Menus fit on screen at every common screen size (full screen, auto UI scale). Usage: sh tests/manual/fit_all.sh
G=${GODOT:-/home/claude/godot/Godot_v4.8-stable_linux.x86_64}
for s in 1280x720 1280x800 1366x768 1440x900 1536x864 1600x900 1920x1080 1920x1200 2560x1440 2560x1600 1280x1024 1024x768 3840x2160 2880x1800; do
  SIZE=$s timeout 120 xvfb-run -a -s "-screen 0 ${s}x24" $G --path . --rendering-driver opengl3 res://tests/manual/fit_qa.tscn 2>&1 | grep -E "^ok|^FAIL"
done
