@echo off
title Apex Legends
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0Apex.ps1" -Chinese
if errorlevel 1 pause
