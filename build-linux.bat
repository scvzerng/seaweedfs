@echo off
REM SeaweedFS Linux Cross-Compilation Script for Windows
REM This script builds the weed binary for Linux amd64 platform

setlocal EnableDelayedExpansion

echo ============================================
echo SeaweedFS Linux Cross-Compilation Script
echo ============================================
echo.

REM Set environment variables for cross-compilation
set GOOS=linux
set GOARCH=amd64
set CGO_ENABLED=0

echo [Step 1] Checking Go installation...
where go >nul 2>nul
if %errorlevel% neq 0 (
    echo ERROR: Go is not installed or not in PATH
    echo Please install Go from https://golang.org/dl/
    exit /b 1
)
echo Go found:
go version
echo.

echo [Step 2] Installing templ compiler if needed...
where templ >nul 2>nul
if %errorlevel% neq 0 (
    echo Installing templ...
    go install github.com/a-h/templ/cmd/templ@latest
    if %errorlevel% neq 0 (
        echo ERROR: Failed to install templ
        exit /b 1
    )
    echo templ installed successfully
) else (
    echo templ already installed
)
echo.

echo [Step 3] Generating gzipped static assets...
cd weed\admin
go run gen_static_gz.go
if %errorlevel% neq 0 (
    echo ERROR: Failed to generate static assets
    exit /b 1
)
cd ..\..
echo Static assets generated successfully
echo.

echo [Step 4] Generating templ files...
cd weed\admin
templ generate ./view
if %errorlevel% neq 0 (
    echo ERROR: Failed to generate templ files
    exit /b 1
)
cd ..\..
echo Templ files generated successfully
echo.

echo [Step 5] Building weed binary for Linux amd64...
echo Build settings:
echo   GOOS=%GOOS%
echo   GOARCH=%GOARCH%
echo   CGO_ENABLED=%CGO_ENABLED%
echo.

go build -ldflags="-w -s" -o weed_linux_amd64 ./weed
if %errorlevel% neq 0 (
    echo ERROR: Failed to build weed binary
    exit /b 1
)

echo.
echo ============================================
echo Build completed successfully!
echo ============================================
echo Output file: weed_linux_amd64
echo.

REM Show file information
if exist weed_linux_amd64 (
    echo File size:
    dir weed_linux_amd64 | find "weed_linux_amd64"
    echo.
    echo Build info:
    echo Platform: Linux amd64
    echo Optimizations: Strip debug symbols (-w -s)
    echo Static binary: No external dependencies
)

echo.
echo You can now deploy weed_linux_amd64 to your Linux server.
echo Example deployment:
echo   1. Copy weed_linux_amd64 to Linux server
echo   2. Rename: mv weed_linux_amd64 weed
echo   3. Make executable: chmod +x weed
echo   4. Run: ./weed server -master -volume -filer
echo.

endlocal