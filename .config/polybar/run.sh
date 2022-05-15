#!/bin/bash

IFS=$'\n'
for entry in $(xrandr --query | grep " connected"); do
    mon=$(cut -d" " -f1 <<< "$entry")
    status=$(cut -d" " -f3 <<< "$entry")

    tray_pos=""
    if [ "$status" == "primary" ]; then
        tray_pos="left"
    fi

    MONITOR=$mon TRAY_POS=$tray_pos polybar -r -c ~/.config/polybar/config top &
    #MONITOR=$mon TRAY_POS=$tray_pos polybar -r -c ~/.config/polybar/config bottom &
done
unset IFS

