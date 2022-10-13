#!/bin/bash
polypid=$(pidof picom)
xbopid=$(pgrep xborders)
if [ -z "$polypid" ]; then
    picom --config ~/.config/picom.conf -b
    [ -z "$xbopid" ] && ~/lemonDots/xborder/xborders --border-radius 10 --border-width 2 --border-rgba '#fd6883ff' & disown
else
    [ -z "$xbopid" ] || kill $xbopid
    kill $polypid
fi

