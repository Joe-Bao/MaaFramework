#!/bin/bash
set -eu
cd "$(dirname "$0")"
read -r -p "游戏窗口端口 / PlayTools port [1717]: " port
read -r -p "截图方式 / Capture: 1 ScreenCaptureKit, 2 PlayTools [1]: " choice
mode=sck
if [[ "$choice" == 2 ]]; then mode=legacy; fi
mkdir -p results
cd results
log="$mode-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee "$log") 2>&1
sw_vers
status=0
../bin/playcover_test "127.0.0.1:${port:-1717}" "$mode" || status=$?
echo "退出码 / Exit: $status. 截图和日志 / Output: $PWD"
read -r -p "按回车结束 / Return to close " _
exit "$status"
