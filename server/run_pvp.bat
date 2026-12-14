@echo off
rem Into The Fire: dedicated server running the PvP scenario (Ran only, the four wings hostile to each other).
rem
rem Keep this file next to itf.exe and run it there. Stop the server by closing the window or with Ctrl+C.
rem
rem Settings are the variables below. Arguments given to this file after its name are passed to the
rem game as well, e.g. run_pvp.bat --port=3000 (a later flag wins).
rem
rem   PORT         UDP port to host on, 1 to 65535. Default 2258. Forward it on your router.
rem   GAME_NAME    Name of the hosted game, shown to players.
rem   PASSWORD     Password players must enter. Empty means no password.
rem                Note: on a shared PC, other users can see it in the process list.
rem   MAX_REWIND   How far back, in ms, shots are checked against what the shooter saw
rem                (0 to 1000). Default is 250; this file uses a lower value, which suits PvP.
rem
rem The scenario (--scenario=b5:pvp) sets the starting world. Scenarios are described in
rem documentation\scenarios.md.
rem
rem itf.console.exe is the console build: the server's log appears in this window.

cd /d "%~dp0"
if not exist "itf.console.exe" (
	echo itf.console.exe not found next to this file.
	pause
	exit /b 1
)

set "PORT=2258"
set "GAME_NAME=PvP"
set "PASSWORD="
set "MAX_REWIND=150"

set "PASSWORD_ARG="
if defined PASSWORD set "PASSWORD_ARG=--password=%PASSWORD%"

itf.console.exe --headless --server --scenario=b5:pvp --game="%GAME_NAME%" --port=%PORT% --max-rewind=%MAX_REWIND% %PASSWORD_ARG% %*

pause
