# Telegram audio through PipeWire

The FreeBSD openal-soft package is built without PipeWire, so Telegram plays
straight to `/dev/dsp`. This gives Telegram alone a private openal-soft.

1. Build openal-soft 1.25.2 (with the `audio/openal-soft` port patches) with
   `-DALSOFT_BACKEND_PIPEWIRE=ON -DALSOFT_REQUIRE_PIPEWIRE=ON`, and add
   `-D__STDC_NO_THREADS__` to both C and C++ flags, or loading fails on `tss_get`.
2. Put the library in `~/.local/lib/openal-pipewire/`.
3. `install -m 755 telegram-pipewire ~/.local/bin/`
4. `sed "s|@HOME@|$HOME|" org.telegram.desktop.service >~/.local/share/dbus-1/services/org.telegram.desktop.service`
5. Copy the Telegram `.desktop` file to `~/.local/share/applications/` and point
   its `Exec` lines at `~/.local/bin/telegram-pipewire`.

Notification sounds: copy `canberra.sh` to `~/.config/plasma-workspace/env/`
and log in again.

Undo: delete what you copied, then restart Telegram.
