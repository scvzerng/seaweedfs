@echo off
REM Simple SeaweedFS Linux Cross-Compilation Script

echo Building SeaweedFS for Linux amd64 platform...
echo.

REM Set cross-compilation environment variables
set GOOS=linux
set GOARCH=amd64
set CGO_ENABLED=0

REM Build
go build -ldflags="-w -s" -o weed_linux_amd64 ./weed

if %errorlevel% equ 0 (
    echo Build successful!
    echo Output file: weed_linux_amd64
    dir weed_linux_amd64 | find "weed_linux_amd64"
) else (
    echo Build failed!
    exit /b 1
)

echo.
echo Deployment instructions:
echo 1. Copy weed_linux_amd64 to Linux server
echo 2. Rename: mv weed_linux_amd64 weed
echo 3. Set executable permission: chmod +x weed
echo 4. Run: ./weed server -master -volume -filer