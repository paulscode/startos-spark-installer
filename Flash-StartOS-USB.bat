@echo off
rem Double-click this file to make a bootable StartOS USB installer.
rem It runs flash-startos-usb.ps1 (which must be in the same folder) and
rem asks Windows for administrator permission so it can write to the USB drive.

powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0flash-startos-usb.ps1" %*
if errorlevel 1 pause
