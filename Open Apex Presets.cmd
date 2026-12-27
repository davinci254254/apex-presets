@echo off
title Apex Presets
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0Apex.ps1"
if errorlevel 1 pause
