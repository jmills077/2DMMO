@echo off
rem Double-click to host the game and get a link anyone can play in a browser.
rem See tools\play_in_browser.ps1 for what it does.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\play_in_browser.ps1" %*
