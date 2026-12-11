@echo off
rem Sets up the engine: see setup.ps1. Double-click it, or: setup.cmd -GameDir "D:\Games\Diablo III\romfs\CPKs"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*
if errorlevel 1 pause
