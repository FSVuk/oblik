@echo off
rem Zemljar launcher — Door 1. Prefers the exported binary; falls back to
rem running from source via the Godot binary if no build exists.
if exist "%~dp0build\zemljar.exe" (
	start "" "%~dp0build\zemljar.exe"
) else (
	start "" "C:\Users\alexa\Documents\Godot\godot.exe" --path "%~dp0"
)
