#!/usr/bin/env bash
# Wake-on-LAN 魔术包发送脚本。
# 用法: ./wol.sh <MAC地址> [广播地址] [端口]
# 示例: ./wol.sh AA:BB:CC:DD:EE:FF 192.168.1.255 9
set -euo pipefail

MAC_RAW="${1:-}"
BROADCAST="${2:-255.255.255.255}"
PORT="${3:-9}"

if [[ -z "$MAC_RAW" ]]; then
  echo "用法: $0 <MAC地址> [广播地址] [端口]" >&2
  exit 1
fi

# 规范化：去掉 : - 空格，转大写，校验 12 位十六进制。
MAC="$(echo "$MAC_RAW" | tr ':-' ' ' | tr -d ' ' | tr '[:lower:]' '[:upper:]')"
if [[ ! "$MAC" =~ ^[0-9A-F]{12}$ ]]; then
  echo "无效 MAC 地址: $MAC_RAW" >&2
  exit 1
fi

# 优先使用系统 wakeonlan；不可用时回退 Python3 发送 UDP 广播。
if command -v wakeonlan >/dev/null 2>&1; then
  echo "使用 wakeonlan 向 $BROADCAST:$PORT 唤醒 $MAC"
  wakeonlan "$MAC_RAW"
  exit 0
fi

if command -v python3 >/dev/null 2>&1; then
  echo "使用 Python3 向 $BROADCAST:$PORT 发送魔术包 $MAC"
  MAC="$MAC" BROADCAST="$BROADCAST" PORT="$PORT" python3 - <<'PY'
import os
import socket

mac = bytes.fromhex(os.environ["MAC"])
packet = b"\xff" * 6 + mac * 16  # 102 字节魔术包

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
sock.sendto(packet, (os.environ["BROADCAST"], int(os.environ["PORT"])))
sock.close()
PY
  exit 0
fi

echo "错误：未找到 wakeonlan 或 python3，无法发送魔术包。" >&2
exit 1
