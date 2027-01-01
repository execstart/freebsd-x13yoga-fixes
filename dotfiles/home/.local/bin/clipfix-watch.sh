#!/bin/sh
stamp=/var/run/clipfix.stamp
last=$(stat -f %m "$stamp" 2>/dev/null || echo 0)
while :; do
  sleep 2
  cur=$(stat -f %m "$stamp" 2>/dev/null || echo 0)
  [ "$cur" = "$last" ] && continue
  last=$cur
  echo "$(date): restart gesture effect" >> /tmp/kwin-gesture-fix.log 2>&1
  sleep 1
  qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect kwin_gestures >> /tmp/kwin-gesture-fix.log 2>&1
  sleep 1
  qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect kwin_gestures >> /tmp/kwin-gesture-fix.log 2>&1
  echo "$(date): gesture effect restarted" >> /tmp/kwin-gesture-fix.log 2>&1
done
