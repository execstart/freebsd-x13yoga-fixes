# Screen off as soon as suspend starts

Turns the display off through KWin while suspend is being prepared, instead
of showing the lock screen.

Install: `doas install -m 555 slab_screen.rc /usr/local/etc/rc.d/slab_screen`
Undo: `doas rm /usr/local/etc/rc.d/slab_screen`
