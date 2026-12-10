#!/bin/sh
# Startskript für Flatpak (/app) – das Programm liegt in share/mpdp
exec python3 /app/share/mpdp/main.py "$@"
