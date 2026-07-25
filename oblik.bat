@echo off
rem Oblik launcher — Door 1. Prefers the exported binary; falls back to
rem running from source via the Godot binary if no build exists.
if exist "%~dp0build\oblik.exe" (
	start "" "%~dp0build\oblik.exe"
) else (
	start "" "C:\Users\alexa\Documents\Godot\godot.exe" --path "%~dp0"
)
