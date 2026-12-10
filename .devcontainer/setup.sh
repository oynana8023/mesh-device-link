#!/usr/bin/env bash
# DeviceMesh Codespaces / Dev Container 环境初始化
# 幂等：重复执行不会重复安装。
set -euo pipefail

FLUTTER_DIR="/usr/local/flutter"
PROFILE_FILE="/etc/profile.d/device-mesh.sh"

echo "==> 检查 Flutter SDK ..."
if [ ! -d "$FLUTTER_DIR" ]; then
  echo "==> 克隆 Flutter stable 到 $FLUTTER_DIR"
  git clone --depth 1 --branch stable https://github.com/flutter/flutter.git "$FLUTTER_DIR"
else
  echo "==> Flutter 已存在，跳过克隆。"
fi

# 写入全局 PATH（供后续登录/非登录 shell 使用）
cat > "$PROFILE_FILE" <<'EOF'
export FLUTTER_HOME="/usr/local/flutter"
export PATH="$PATH:/usr/local/flutter/bin"
EOF
chmod +x "$PROFILE_FILE"

export PATH="$PATH:$FLUTTER_DIR/bin"

# 关闭 Flutter 遥测（云端环境默认不上报）
flutter config --no-analytics >/dev/null 2>&1 || true

echo "==> Flutter 版本："
flutter --version || true

# Android cmdline-tools 按需安装（骨架阶段不强制）。
# 需要构建 APK 时，取消下面注释并接受 licenses：
#   sudo apt-get install -y android-sdk-platform-tools
#   sdkmanager "platform-tools" "platforms;android-34"
#   sdkmanager --licenses

echo "==> 环境初始化完成。"
