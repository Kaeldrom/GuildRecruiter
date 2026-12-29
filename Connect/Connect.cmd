@echo off
title Guild Recruiter Connect
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0GuildSync.ps1" connect
if errorlevel 1 pause
