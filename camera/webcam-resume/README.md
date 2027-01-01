# Webcam after suspend

devd restarts the webcamd drivers when the cameras come back. Use it together
with `../cuse-leak`, without which stopping webcamd can wedge the system.
The USB device matches in `webcam-ir.conf` are specific to this laptop.

Install: `./install.sh`
