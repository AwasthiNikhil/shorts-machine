@echo off
rem Windows version of ./rw: runs rw.py with the project-local Python; all caches stay inside this folder.
cd /d "%~dp0"
.venv\Scripts\python.exe -X utf8 -W ignore rw.py %*
