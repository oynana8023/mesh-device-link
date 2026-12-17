# 09 · 云端开发与在线编译流程

> 目标：全程在云端开发，代码推送到 GitHub，由 CI 在线编译产出安装包与产物；本地不装重型环境也能迭代。

## 1. 整体流程

```
GitHub 仓库
  ├─ .devcontainer/devcontainer.json   云端开发环境固化（Codespaces）
  ├─ 分支: main / feature/*
  ├─ PR / Push ──▶ GitHub Actions
  │     ├─ analyze   静态分析 + 格式化检查
  │     ├─ android   构建 Release APK
  │     ├─ web       构建 Web 产物
  │     └─ desktop   构建 Windows 安装包（Windows runner）
  └─ Release 附件  归档各端构建产物
```

## 2. 云端开发环境（GitHub Codespaces）

### 2.1 devcontainer 职责
- 固化基础镜像、系统依赖、SDK 版本与扩展。
- `post-create` 脚本自动安装 Flutter、JDK、Android 命令行工具等。
- 换机、换人、新会话启动后环境一致，避免"在我机器上能跑"。

### 2.2 环境清单（devcontainer 内）
| 组件 | 用途 |
|---|---|
| Flutter SDK（稳定版） | 客户端开发与调试 |
| Dart SDK | 跟随 Flutter |
| JDK 17 | Android 构建 |
| Android cmdline-tools / platform-tools | 设备识别、构建支持 |
| Node.js 20 LTS | relay 服务骨架与工具链 |
| Melos | 多包脚本管理 |
| Git、GitHub CLI | 提交与 PR 操作 |

### 2.3 打开方式
1. 仓库页面 → `Code` → `Codespaces` → `Create codespace on main`。
2. 容器构建完成后终端就绪；首次启动执行环境初始化脚本。
3. 也可在本地 VS Code 用 Dev Container 连接同一配置。

> 成本提示：Codespaces 按核数与时长计费；日常开发选 2 核即可，重构建交给 Actions。

## 3. 分支与协作策略

| 分支 | 用途 | 规则 |
|---|---|---|
| `main` | 可发布主干 | 保护分支，PR 合并；CI 全绿方可合入 |
| `feature/*` | 功能开发 | 从 `main` 切出，完成后提 PR |
| `fix/*` | 缺陷修复 | 紧急修复可直接提 PR 回主干 |

- 提交信息遵循 conventional commits（`feat:` / `fix:` / `docs:` / `chore:`）。
- 协议变更先改 `ds_protocol` 与文档，再改端侧实现。

## 4. GitHub Actions 工作流

### 4.1 工作流一览

| 文件 | 触发 | Runner | 产物 |
|---|---|---|---|
| `analyze.yml` | PR、push 到 main | ubuntu-latest | 分析/格式检查结果 |
| `build-android.yml` | push 到 main、手动 | ubuntu-latest | Release APK（artifact） |
| `build-web.yml` | push 到 main、手动 | ubuntu-latest | Web 构建产物（artifact） |
| `build-desktop.yml` | 手动、打标签 | windows-latest | Windows 安装包（artifact） |

### 4.2 构建约束（重要）
- **Linux runner 不能交叉编译 Windows 桌面包**：Flutter Windows 应用必须在 `windows-latest` 上构建。
- Android APK、Web 产物可在 Linux runner 构建。
- 依赖缓存：Pub 缓存、Gradle 缓存按 key 缓存，缩短构建时间。
- 产物保留期限按仓库策略设置；正式版本归档到 GitHub Release。

### 4.3 典型步骤（analyze）
1. 检出代码。
2. 安装指定版本 Flutter（`subosito/flutter-action`）。
3. `flutter pub get`（workspace 内各包）。
4. `dart format --output=none --set-exit-if-changed .`
5. `flutter analyze`。
6. 任意一步失败则工作流标红，阻止合入。

### 4.4 典型步骤（android）
1. 检出代码 + 缓存 Pub/Gradle。
2. 安装 Flutter、JDK 17、Android SDK 许可。
3. `flutter build apk --release`。
4. 上传 APK 为 Actions artifact。

### 4.5 典型步骤（desktop）
1. `windows-latest` runner，安装 Flutter。
2. `flutter build windows --release`。
3. 打包安装产物（MSIX/便携目录）并上传 artifact。

## 5. 产物分发（首发阶段）

- 构建产物先存 Actions artifact，供下载自测。
- 正式版本通过 GitHub Release 归档：APK、Windows 安装包、Web 包。
- 不依赖应用商店首发；后续上架再补对应签名与渠道流程。

## 6. 本地兜底（不强制联网）

- 即使云端服务不可用，仓库内 `devcontainer` 配置与 CI 脚本可在本地 Docker/VS Code 复现。
- 开发与构建优先免费额度与本地工具，不使用付费会员/积分服务。

## 7. 常用命令速查

> 在 Codespace 或本地 workspace 根目录执行：

```bash
# 安装 melos（如未在环境中预置）
dart pub global activate melos

# 引导工作区（拉取所有包依赖）
melos bootstrap

# 分析全部包
melos analyze

# 格式化
melos format

# 构建 Android（需 Android 环境）
cd apps/mobile && flutter build apk --release

# Android Kotlin 侧车增量编译预检（不打包 APK，验证原生代码可编译）
# 需显式指定 JDK17；出口为 HTTPS 代理时，JDK truststore 需信任代理根 CA，
# 否则 Gradle 拉依赖报 PKIX path building failed。
export JAVA_HOME=~/jdk17
export ANDROID_HOME=~/android-sdk
cd apps/mobile/android && ./gradlew :app:compileDebugKotlin

# 构建 Web
cd apps/mobile && flutter build web

# 构建 Windows（需 Windows 环境）
cd apps/desktop && flutter build windows --release
```

## 8. CI 质量门禁

合并到 `main` 必须满足：
- `analyze` 工作流通过（格式 + 静态分析无错误）。
- 对应端构建工作流成功（改动端必须跑通）。
- 无未处理的安全自查项（见 `08-security-permission-model.md` 清单）。
