#!/usr/bin/env bash
# calendar.sh — Super+C. Opens Calendar (ewe-calendar); without it GNOME
# Calendar if present, otherwise pops a notification with the current month.

set -u

if command -v ewe-calendar >/dev/null 2>&1; then
    exec ewe-calendar
elif command -v gnome-calendar >/dev/null 2>&1; then
    exec gnome-calendar
elif command -v notify-send >/dev/null 2>&1; then
    notify-send " $(date '+%A, %d %B %Y')" "$(cal)"
fi
