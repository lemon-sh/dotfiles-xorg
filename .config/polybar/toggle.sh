#!/bin/bash
polypid=$(pidof polybar)
if [ -z "$polypid" ]; then
    ~/.config/polybar/run.sh
else
    kill $polypid
fi

