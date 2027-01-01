#!/bin/sh
pkill -u "$USER" -x pipewire-pulse
pkill -u "$USER" -x wireplumber
pkill -u "$USER" -x pipewire
sleep 1
pipewire &
i=0
while ! pgrep -qx pipewire && [ $i -lt 25 ]; do sleep 0.2; i=$((i+1)); done
sleep 2
pgrep -qx wireplumber || wireplumber &
pipewire-pulse &
