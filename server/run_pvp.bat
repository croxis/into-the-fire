@echo off
rem Into The Fire: dedicated server running the PVP scenario. Keep this file next to itf.exe and run it there.
rem The other settings are in server.cfg beside the game; the first start writes it and stops so you
rem can review it. Stop the server by closing the window or with Ctrl+C.
rem itf.console.exe is the console build: the server's log appears in this window.

cd /d "%~dp0"
if not exist "itf.console.exe" (
	echo itf.console.exe not found next to this file.
	pause
	exit /b 1
)

itf.console.exe --headless --server --scenario=b5:pvp %*

pause
