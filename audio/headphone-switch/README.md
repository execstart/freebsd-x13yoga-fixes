# Switch between speakers and headphones on jack plug

FreeBSD shows the ALC285 speakers and headphone jack as two devices, so the
default output has to follow the jack. The devd rule has priority 20 because
the stock rules in `/etc/devd/snd.conf` win a tie at priority 0.

Install (run as your own user):

    sed "s/@USER@/$(id -un)/g" snd-autoswitch.sh >/tmp/snd-autoswitch.sh
    doas install -m 755 /tmp/snd-autoswitch.sh /usr/local/sbin/
    doas install -m 644 snd-autoswitch.conf /usr/local/etc/devd/
    doas service devd restart

Check: plug and unplug, then `grep snd-autoswitch /var/log/messages`.

Speaker filters: to use your own PipeWire filter chain for the speakers, set
`SPEAKER_SINK` in the script to its node name. No speaker profiles are
included here.

Undo: `doas rm /usr/local/sbin/snd-autoswitch.sh /usr/local/etc/devd/snd-autoswitch.conf; doas service devd restart`
