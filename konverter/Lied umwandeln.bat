@echo off
chcp 65001 >nul
where uv >nul 2>nul || (echo Das Programm "uv" fehlt: https://docs.astral.sh/uv & pause & exit /b 1)
uv run --no-project --python 3.12 --with numpy --with numba --with imageio-ffmpeg python "%~dp0umwandeln.py" %*
pause
