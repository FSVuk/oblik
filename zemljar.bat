@echo off
rem Zemljar launcher — boots the app directly, no editor, no console window.
rem Stand-in for the exported zemljar.exe that arrives with M1.
start "" "C:\Users\alexa\Documents\Godot\godot.exe" --path "%~dp0"
