# On-screen keyboard for tablet mode (KDE)

wvkbd changed to work on KWin, with Ctrl, Alt and Meta keys. It shows only
while a text field has focus. Needs `../tablet-mode`.

Build and install:

    cd src && gmake LAYOUT=deskintl PKGS='wayland-client xkbcommon pangocairo epoll-shim' wvkbd-deskintl
    install -m 755 wvkbd-deskintl ~/.local/bin/wvkbd-kde
    install -m 755 wvkbd-deskintl ~/.local/bin/wvkbd-handle
    install -m 755 slab-osk ../tablet-keyboard.sh ~/.local/bin/
    sed "s|@HOME@|$HOME|" ../tablet-keyboard.desktop >~/.config/autostart/tablet-keyboard.desktop
