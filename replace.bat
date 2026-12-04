@echo off
chcp 936 >nul
setlocal EnableExtensions EnableDelayedExpansion
title 木偶样式

cd /d "%~dp0"
set "ROOT=%~dp0"
set "CFG=%ROOT%data\style.cfg"
set "GLB=%ROOT%assets\puppet_custom.glb"
rem ---- 找 Godot：先找工程自带的 .tools，再退到系统安装 ----
set "GODOT="
if exist "%ROOT%.tools\Godot_v4.4-stable_win64.exe" set "GODOT=%ROOT%.tools\Godot_v4.4-stable_win64.exe"
if not defined GODOT for %%F in ("%ROOT%.tools\Godot*.exe") do set "GODOT=%%~F"
if not defined GODOT for %%P in (godot.exe godot4.exe) do if not defined GODOT if not "%%~$PATH:P"=="" set "GODOT=%%~$PATH:P"
set "GODOTC=%ROOT%.tools\Godot_v4.4-stable_win64_console.exe"
set "PICKER=%ROOT%tools\pick_model.ps1"

if not exist "%ROOT%data" mkdir "%ROOT%data"
if not exist "%ROOT%assets" mkdir "%ROOT%assets"

rem ---- 读当前样式 ----
set "CUR=classic"
if exist "%CFG%" (
    for /f "usebackq tokens=1,* delims==" %%A in ("%CFG%") do (
        if /i "%%A"=="style" set "CUR=%%B"
    )
)

rem ---- 支持命令行直达（不弹菜单）----
if /i "%~1"=="classic" goto :do_classic
if /i "%~1"=="custom"  goto :do_custom_pick
if /i "%~1"=="status"  goto :status

:menu
cls
echo ============================================================
echo                     木 偶 样 式
echo ------------------------------------------------------------
if /i "!CUR!"=="custom" (
    echo   当前：自定义模型  ^(assets\puppet_custom.glb^)
) else (
    echo   当前：原版木质人偶
)
echo ------------------------------------------------------------
echo    [1] 更换为原版木偶
echo        程序化生成的木质人偶，21 根骨骼，无手指
echo.
echo    [2] 自定义模型样式
echo        弹出文件选择框，挑一个 VRM / GLB 模型
echo        会复制一份到 assets\ 里，之后运行不再依赖原文件
echo.
echo    [3] 退出
echo        不做任何更改，保持原样
echo ============================================================
echo.
choice /c 123 /n /t 30 /d 3 /m "请选择 [1-3]，30 秒不选默认退出: "
if errorlevel 3 goto :bye
if errorlevel 2 goto :do_custom_pick
if errorlevel 1 goto :do_classic


rem ============================================================ 1. 原版
:do_classic
call :write_cfg classic
echo.
echo ============================================================
echo    已切换到：原版木质人偶
echo    模型：scenes\PuppetModel.tscn ^(程序化生成^)
echo    手指：无（原版骨架没有手指骨）
echo ============================================================
goto :ask_launch


rem ============================================================ 2. 自定义
:do_custom_pick
if not exist "%PICKER%" (
    echo.
    echo [错误] 缺少文件选择脚本: %PICKER%
    goto :fail
)
if not exist "%GODOTC%" (
    if not exist "%GODOT%" (
        echo.
        echo [错误] 找不到 Godot。下载 Godot 4.4 stable 解压到 .tools\，或加进 PATH。
        goto :fail
    )
)

echo.
echo 正在打开文件选择框...
echo.
set "PICKED="
for /f "usebackq delims=" %%F in (`powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%PICKER%" 2^>nul`) do set "PICKED=%%F"

if not defined PICKED (
    echo 已取消选择，未做任何更改。
    echo.
    pause
    exit /b 0
)

if not exist "!PICKED!" (
    echo [错误] 选中的文件不存在: !PICKED!
    goto :fail
)

echo 选中：!PICKED!
echo.

if /i "!PICKED!"=="%GLB%" (
    echo 选的就是当前正在用的模型，跳过复制。
) else (
    echo 正在复制到 assets\puppet_custom.glb ...
    copy /y "!PICKED!" "%GLB%" >nul
    if errorlevel 1 (
        echo [错误] 复制失败。可能文件被占用，或没有写入权限。
        goto :fail
    )
    rem copy 会保留源文件的修改时间。如果挑中的模型比导入缓存还旧，Godot 可能判定
    rem "文件没变" 而继续用旧缓存 —— 必须把时间戳显式刷成现在。
    powershell -NoProfile -Command "(Get-Item '%GLB%').LastWriteTime = Get-Date" >nul 2>&1
    echo 复制完成。
)

call :write_cfg custom

rem 换模型后必须让 Godot 重新导入一次，否则跑的还是上一份缓存
echo.
echo 正在让 Godot 重新导入模型（首次约 10-30 秒，请稍候）...
if exist "%GODOTC%" (
    "%GODOTC%" --headless --path "%ROOT%." --editor --quit >nul 2>&1
) else (
    "%GODOT%" --headless --path "%ROOT%." --editor --quit >nul 2>&1
)
echo 导入完成。
echo.
echo ============================================================
echo    已切换到：自定义模型
echo    模型：assets\puppet_custom.glb
echo    来源：!PICKED!
echo    手指：已开启抓取点（有手指骨就能逐根掰）
echo ============================================================
goto :ask_launch


rem ============================================================ 3. 退出
:bye
echo.
echo 未做任何更改，保持原样。
echo.
pause
exit /b 0


rem ============================================================ 工具
:write_cfg
> "%CFG%" echo # Puppet style config - rewritten by replace.bat, do not edit by hand
>> "%CFG%" echo # style: classic = built-in wooden mannequin / custom = assets/puppet_custom.glb
>> "%CFG%" echo # fingers: 1 = add fingertip grab handles for the custom model
>> "%CFG%" echo.
>> "%CFG%" echo style=%~1
>> "%CFG%" echo fingers=1
exit /b 0


:ask_launch
echo.
choice /c YN /n /t 15 /d Y /m "现在启动吗？(Y/N，15 秒后默认 Y): "
if errorlevel 2 exit /b 0
call "%ROOT%openXR.bat"
exit /b 0


:status
echo ============================================================
if /i "!CUR!"=="custom" (
    echo    当前样式：自定义模型
    echo    模型：assets\puppet_custom.glb
) else (
    echo    当前样式：原版木质人偶
    echo    模型：scenes\PuppetModel.tscn ^(程序化生成^)
)
echo ============================================================
exit /b 0


:fail
echo.
pause
exit /b 1
