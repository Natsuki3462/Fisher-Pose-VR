@echo off
chcp 936 >nul
setlocal EnableExtensions EnableDelayedExpansion
title VR 木偶摆姿台

rem ============================================================
rem  默认以管理员身份运行 —— 非管理员时 OpenXR 拿不到头显
rem ============================================================
if /i "%~1"=="--elevated" goto :elevated
fltmc >nul 2>&1
if not errorlevel 1 goto :elevated

echo 需要管理员权限（否则 OpenXR 进不去 VR 模式），正在请求提权...
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '--elevated' -Verb RunAs"
if errorlevel 1 (
    echo.
    echo [错误] 提权失败。请右键 openXR.bat - 以管理员身份运行。
    pause
)
exit /b

:elevated
cd /d "%~dp0"
set "ROOT=%~dp0"
rem ---- 找 Godot：先找工程自带的 .tools，再退到系统安装 ----
set "GODOT="
if exist "%ROOT%.tools\Godot_v4.4-stable_win64.exe" set "GODOT=%ROOT%.tools\Godot_v4.4-stable_win64.exe"
if not defined GODOT for %%F in ("%ROOT%.tools\Godot*.exe") do set "GODOT=%%~F"
if not defined GODOT for %%P in (godot.exe godot4.exe) do if not defined GODOT if not "%%~$PATH:P"=="" set "GODOT=%%~$PATH:P"
set "APPDATA=%ROOT%.tools\appdata"
set "LOCALAPPDATA=%ROOT%.tools\appdata"
set "XR_RUNTIME_JSON="
set "STEAMVR_JSON="

echo ============================================================
echo    VR 木偶摆姿台   Godot 4.4 + OpenXR      [管理员]
echo ------------------------------------------------------------
echo    左摇杆 移动   右摇杆左右 转身   右摇杆前后 升降
echo    A/X 回原点    Grip 抓关节   扳机 按面板
echo ============================================================
echo.

if not exist "%GODOT%" (
    echo [错误] 找不到 Godot 主程序。
    echo        两种办法任选其一:
    echo          1^) 下载 Godot 4.4 stable ^(win64^)，解压到本目录的 .tools 文件夹
    echo          2^) 把 godot.exe 加进系统 PATH
    echo.
    pause
    exit /b 1
)

if not exist "%ROOT%.tools\appdata" mkdir "%ROOT%.tools\appdata"
if not exist "%ROOT%output" mkdir "%ROOT%output"

rem ---- 找 SteamVR 的 OpenXR 运行时清单 ----
for %%D in ("C:\Program Files (x86)\Steam" "D:\Steam" "D:\SteamLibrary" "E:\Steam" "E:\SteamLibrary") do (
    if exist "%%~D\steamapps\common\SteamVR\steamxr_win64.json" set "STEAMVR_JSON=%%~D\steamapps\common\SteamVR\steamxr_win64.json"
)

rem ---- SteamVR 是否在跑 ----
set "VR_RUNNING="
tasklist /fi "imagename eq vrserver.exe" 2>nul | find /i "vrserver.exe" >nul
if not errorlevel 1 set "VR_RUNNING=1"
if defined VR_RUNNING (echo SteamVR: 正在运行) else (echo SteamVR: 未运行)
echo （实际使用的 OpenXR 运行时，Godot 启动后会在控制台打印）
echo.

echo  请选择串流方式:
echo    [1] Virtual Desktop / VDXR   不启动 SteamVR，用系统默认 OpenXR 运行时
echo    [2] SteamVR                  启动 SteamVR，并强制用它当 OpenXR 运行时
echo    [3] 直接启动                 什么都不改
echo.
choice /c 123 /n /t 12 /d 1 /m "12 秒内不选，默认 [1]: "

if errorlevel 3 goto launch_plain
if errorlevel 2 goto launch_steamvr
goto launch_vdxr


:launch_vdxr
echo.
echo [模式] Virtual Desktop / VDXR
if defined VR_RUNNING (
    echo [注意] 检测到 SteamVR 正在运行。VDXR 模式下 SteamVR 会占住头显，
    echo        导致 OpenXR 报「没有头显」。建议先退出 SteamVR 再运行。
    echo        如果你确实要在 SteamVR 里玩，请改选 [2]。
    echo.
    pause
)
set "XR_RUNTIME_JSON="
goto launch


:launch_steamvr
echo.
echo [模式] SteamVR
call :ensure_steamvr
if defined STEAMVR_JSON (
    set "XR_RUNTIME_JSON=!STEAMVR_JSON!"
    echo [2/2] 强制 OpenXR 运行时 = SteamVR
    echo       如果窗口里仍显示未进入 VR，说明 SteamVR 运行时没接受协商，
    echo       请改试 [1] VDXR 模式（先退出 SteamVR）
) else (
    echo [2/2] 没找到 SteamVR 的 OpenXR 清单，将用系统默认运行时
)
goto launch


:launch_plain
echo.
echo [模式] 直接启动，不改环境


:launch
echo.
echo 启动 Godot ...（窗口左上角会显示 XR 状态，按 F5 可重试）
echo.
"%GODOT%" --path "%ROOT%." --resolution 1280x720 --position 80,60

echo.
echo ------------------------------------------------------------
echo 本次导出的 JSON 与人偶图都在:
echo   %ROOT%output
echo ------------------------------------------------------------
pause
exit /b 0


:ensure_steamvr
tasklist /fi "imagename eq vrserver.exe" 2>nul | find /i "vrserver.exe" >nul
if not errorlevel 1 (
    echo [1/2] SteamVR 已在运行
    exit /b 0
)
echo [1/2] 正在启动 SteamVR ...
start "" "steam://rungameid/250820"
set "TRIES=0"
:waitvr
timeout /t 2 /nobreak >nul
set /a TRIES+=1
tasklist /fi "imagename eq vrserver.exe" 2>nul | find /i "vrserver.exe" >nul
if not errorlevel 1 (
    echo        SteamVR 已就绪
    exit /b 0
)
if !TRIES! lss 30 goto waitvr
echo        [警告] 等了 60 秒仍未检测到 vrserver.exe，继续启动
exit /b 0
