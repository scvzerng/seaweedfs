@echo off
REM SeaweedFS 多架构交叉编译脚本
REM 支持：Linux AMD64, Linux ARM64, Darwin AMD64, Darwin ARM64

setlocal EnableDelayedExpansion

echo ============================================
echo SeaweedFS 多架构交叉编译脚本
echo ============================================
echo.

REM 检查参数
if "%1"=="" (
    echo 使用方法: build-multi-arch.bat [平台]
    echo.
    echo 支持的平台:
    echo   linux-amd64   - Linux 64位
    echo   linux-arm64   - Linux ARM64
    echo   darwin-amd64  - macOS 64位
    echo   darwin-arm64  - macOS ARM (M1/M2)
    echo   all           - 编译所有平台
    echo.
    echo 示例:
    echo   build-multi-arch.bat linux-amd64
    echo   build-multi-arch.bat all
    exit /b 1
)

REM 定义编译函数
:build_platform
set platform=%1
set output=weed_%platform%

echo.
echo 正在编译 %platform%...
echo 输出文件: %output%

REM 解析平台参数
for /f "tokens=1,2 delims=-" %%a in ("%platform%") do (
    set GOOS=%%a
    set GOARCH=%%b
)

set CGO_ENABLED=0

echo 编译设置:
echo   GOOS=!GOOS!
echo   GOARCH=!GOARCH!
echo   CGO_ENABLED=!CGO_ENABLED!

go build -ldflags="-w -s" -o %output% ./weed

if !errorlevel! equ 0 (
    echo %platform% 编译成功！
    dir %output% | find "%output%"
) else (
    echo %platform% 编译失败！
    exit /b 1
)

goto :eof

REM 主逻辑
if "%1"=="all" (
    echo 编译所有平台...
    call :build_platform linux-amd64
    call :build_platform linux-arm64
    call :build_platform darwin-amd64
    call :build_platform darwin-arm64
) else (
    call :build_platform %1
)

echo.
echo ============================================
echo 编译完成！
echo ============================================
echo.

REM 显示所有生成的文件
if "%1"=="all" (
    echo 生成的文件:
    dir weed_* | find "weed_"
)

echo.
echo 部署说明（Linux）:
echo 1. 复制文件到服务器
echo 2. 重命名: mv weed_platform weed
echo 3. 设置权限: chmod +x weed
echo 4. 运行服务: ./weed server -master -volume -filer

endlocal