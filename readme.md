# opensuse Niri+Noctalia setup script

![screenshot](./assets/screenshot.png)

It's recommended to use opensuse tumbleweed minimal installation. After installing, run init.sh, then run outputs_set.sh after reboot.

## arch_init

This script will install some necessary software and set up system configurations. And for Chinese users, set the Chinese font family and install kmscon,fcitx5 (determined through the ```$LANG``` environment variable).

## outputs_set

This script gets the output device resolution through ```niri msg outputs```, updates niri and xwayland display settings, and for Chinese users, it also updates the font size in kmscon.

