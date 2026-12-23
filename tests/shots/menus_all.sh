#!/usr/bin/env bash
# Every menu screen at 1280x720, 1920x1080, 2560x1440 and on a 4:3 screen (or the SIZES given). OUT=<folder>
G=${G:-/home/claude/godot/Godot_v4.8-stable_linux.x86_64}
cd "$(dirname "$0")/../.." || exit 1
for s in ${SIZES:-1280x720 1920x1080 2560x1440 1024x768}; do
  BD_THIS_PC_ONLY=1 timeout 400 xvfb-run -a -s "-screen 0 ${s}x24" "$G" --rendering-driver opengl3 --audio-driver Dummy --resolution "$s" --path . res://tests/shots/menus_shot.tscn
done
