@echo off
rem Lance le serveur de course. Page admin : http://localhost:8080
cd /d "%~dp0"
node server.js %*
pause
