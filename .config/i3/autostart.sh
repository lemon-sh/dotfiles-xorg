#!/bin/sh

"$HOME/.config/i3/vm-guest.sh" &
/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1 &

if [ "$(systemd-detect-virt 2>/dev/null)" = microsoft ]; then
  picom --config "$HOME/.config/picom.conf" --backend xrender &
else
  picom --config "$HOME/.config/picom.conf" &
fi

setxkbmap pl
feh --bg-fill "$HOME/wallpaper"
dunst &
"$HOME/.config/polybar/run.sh" &
flameshot &
nm-applet &
