#!/bin/sh
# usage: snd-autoswitch.sh dsp0|dsp1
U=@USER@
RUNDIR=/var/run/xdg/@USER@      # must equal $XDG_RUNTIME_DIR
SPEAKER_SINK=pcm0.play        # or the name of your filter-chain sink
STATE=/var/run/snd-autoswitch.state
HOLD=3                        # seconds to ignore the opposite event after a switch

case "$1" in
    dsp1) unit=1; sink=pcm1.play ;;
    dsp0) unit=0; sink=$SPEAKER_SINK ;;
    *)    exit 0 ;;
esac

now=$(date +%s)
if [ -r "$STATE" ]; then
    read last_dsp last_ts < "$STATE"
    [ "$last_dsp" = "$1" ] && exit 0                 # already in this state
    if [ $((now - last_ts)) -lt $HOLD ]; then        # opposite event too soon: bounce
        logger -t snd-autoswitch "ignored $1 (bounce)"
        exit 0
    fi
fi
echo "$1 $now" > "$STATE"

sysctl hw.snd.default_unit=$unit
su -l "$U" -c "env XDG_RUNTIME_DIR=$RUNDIR pactl set-default-sink $sink"
logger -t snd-autoswitch "$1 -> $sink"
