# InputActions gestures dead after login

On some logins InputActions sees no touchpad input until its configuration
is reloaded. This reloads it until a touch is seen. The cause is unknown.

    install -m 755 inputactions-reload ~/.local/bin/
    sed "s|@HOME@|$HOME|" inputactions-reload.desktop >~/.config/autostart/inputactions-reload.desktop
