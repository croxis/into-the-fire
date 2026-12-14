rm export/itf.zip
rm export/ITF/README.md
rm export/ITF/CREDITS
cp README.md export/ITF/README.md
cp CREDITS.md export/ITF/CREDITS.md
cp server/run_*.sh server/run_*.bat server/itf-server.service export/ITF/
godot --headless --export-debug "Windows Desktop" export/ITF/itf.exe
godot --headless --export-debug "Linux/X11" export/ITF/itf.x86_64
cd export
zip -r itf.zip ITF
