# Slow suspend with dead Wi-Fi (Intel AX201, iwlwifi)

One suspend stalled for about 2 minutes and Wi-Fi stayed dead until reboot.
`iwlwifi_fix` detaches the driver before suspend and attaches it on resume.
Confirmed working on 2027-01-01; the cause itself was never proven.

Install: `doas install -m 555 iwlwifi_fix /usr/local/etc/rc.d/`
The PCI address in it (pci0:0:20:3) is specific to this laptop.
