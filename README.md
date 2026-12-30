<p align="center">
  <img src="Support/AppIcon.png" width="120" alt="mrun app icon">
</p>

<h1 align="center">mrun</h1>

<p align="center"><strong>Multiple Run</strong> — macOS 多项目一键运行终端</p>

<p align="center">
  <a href="https://github.com/SolidZORO/mrun/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/SolidZORO/mrun?label=download&color=00b341&cacheSeconds=300"></a>
  <a href="https://github.com/SolidZORO/mrun/actions/workflows/mrun-ci.yml"><img alt="CI" src="https://github.com/SolidZORO/mrun/actions/workflows/mrun-ci.yml/badge.svg"></a>
</p>

适合这样的日常：一个仓库里有 `web`、`api`、`admin` 好几个端，再加上别的项目，
以前要开三个 Terminal 窗口来回切，现在只需要一个 `mrun.app`。

## 预览

![mrun 运行多个项目](assets/images/v0.1.3/1_run.png?v=2)

![mrun 设置与终端外观](assets/images/v0.1.3/2_setting.png?v=2)

## 功能

- **多标签、多服务**：一个标签对应一组项目 / 服务，标签之间独立运行，各自保留终端输出；
  设置里可拖拽调整服务顺序，保存后工具栏和分列视图同步生效。
- **勾选即运行**：勾选某个服务立即启动，取消勾选立即停止；启动时只拉起已勾选的服务。
- **一键控制**：工具栏最左侧三个图标按钮分别是启动、重启、停止，作用于当前标签已勾选的服务。
- **关闭即清理**：退出应用会向所有服务进程组发送 `SIGTERM`，超时后 `SIGKILL`，不留后台
  `pnpm` / Node 子进程。
- **自动记忆**：标签、服务目录、命令、勾选状态、当前选中的标签与服务都保存在
  `~/.config/mrun/config.json`，分列模式也会记住，下次打开继续使用。
- **单行实时状态**：顶部一行显示运行状态、PID、运行时长、进程组内进程数、CPU、内存、
  监听端口和项目目录；每 2 秒刷新一次。点击端口可直接在浏览器打开
  `http://localhost:<端口>`。
- **分列视图**：标签栏右侧的分列按钮可在「竖排 / 横排 / 默认单屏」之间切换，把当前项目的
  多个服务（如 Admin / API / H5）同时列在一个窗口里；每个分栏四周保留 5px 留白，点击分栏
  任意位置即可选中对应服务。
- **终端外观**：`设置 → 终端外观` 里可以选配色主题、调背景不透明度和字体大小。内置
  `Monokai`、`Matrix` 和 `跟随系统`，并支持读取 Terminal 的 `.terminal` 主题文件。
- **透明只作用于终端内容**：终端背景可透明透出后面的窗口，但工具栏、四周 5px 留白和
  圆角跟随同一终端底色；5px 留白属于终端内边距，不会出现割裂的深色边框。
- **字体大小**：5–20 pt 可调，默认 12 pt；保存后立即应用到所有标签的终端。
- **自动更新**：默认开启。启动时及每隔数小时读取 GitHub Releases 的 `version.json`，
  发现新版本会弹窗提示；点击「立即更新」后显示下载百分比进度，校验 SHA-256、替换应用并
  重启，重启后恢复更新前正在运行的服务。点击「稍后」本次不再打扰；点击「不再提醒」会
  关闭 `设置 → 软件更新` 里的自动更新开关。应用菜单里也可以手动「检查更新…」。
- **关于 mrun**：应用菜单「关于 mrun」显示版本号、版权信息和项目 GitHub 地址。
- **原生、轻量**：SwiftUI + SwiftTerm，无 Electron、无 WebView；打包产物就是
  `mrun.app`。

## 下载

前往 [GitHub Releases](https://github.com/SolidZORO/mrun/releases/latest) 下载最新版本，
文件名为 `mrun_v<版本>_macos_arm64.zip`（例如 `mrun_v0.1.4_macos_arm64.zip`），
同时附带 `.sha256` 校验文件。

解压后得到 `mrun.app`，拖进「应用程序」即可。系统要求 macOS 14 或更新版本；
Release 资产目前是 Apple Silicon（arm64）构建。

应用使用 ad-hoc 签名，没有经过 Apple 公证。如果 macOS 提示无法打开，可以右键选择
「打开」，或者执行：

```bash
xattr -dr com.apple.quarantine /Applications/mrun.app
```

## 从源码构建

需要 macOS 14+、Xcode 26 / Swift 6.2+。

```bash
git clone https://github.com/SolidZORO/mrun.git
cd mrun
swift test
./scripts/build-app.sh
open dist/mrun.app
```

构建产物是 `dist/mrun.app`，使用本机 ad-hoc 签名，不依赖开发者证书。重新生成图标：

```bash
./scripts/gen-icon.sh
```

## 使用

1. 顶部标签代表一组项目。点 `+` 添加标签，点齿轮进入设置，右键标签可编辑或关闭。
2. 每个服务前有复选框和状态点：
   - 勾选会立即启动该服务，取消勾选会停止它。
   - 点服务名称会把下方终端切换到该服务；其他服务仍在后台继续运行。
3. 工具栏左侧三个图标按钮：
   - `▶` 启动当前标签里已勾选但尚未运行的服务。
   - `↻` 重启当前标签里已勾选的服务。
   - `■` 停止当前标签里的全部服务。
4. 点击齿轮进入设置。默认停在当前标签的编辑页（标签名称自动获得焦点），
   点左侧「终端外观」才切换到主题、透明度和字体大小；「软件更新」里可以开关自动更新。
5. 关闭主窗口即退出应用，并清理全部服务进程。

应用启动时只恢复标签和勾选状态，不会自动把所有服务跑起来；按需点 `▶` 即可。

首次启动会自动创建 `~/.config/mrun/config.json`，并生成一个可编辑的示例配置；
在设置里把项目目录和启动命令改成自己的即可。

顶部右侧状态区始终只有一行。运行中显示状态、`PID`、运行时长、进程数、CPU、内存、
监听端口和项目目录；目录过长时可悬停查看完整路径，终端输出区域会保留完整宽度。

### 快捷键

- `⌘,`：打开设置
- `⌘N`：新建项目标签
- `⌘\`：切换分列（竖排 → 横排 → 关闭）

## 终端外观

主题、透明度和字体大小都只在 `设置 → 终端外观` 里调整，不会占用主界面。

- **配色主题**：`跟随系统`、`Monokai`、`Matrix`。
- **背景不透明度**：范围 15%–100%；`terminalBackgroundOpacity` 省略时跟随主题默认值，
  例如 `Monokai.terminal` 自带 75% 透明度。
- **字体大小**：5–20 pt，默认 12 pt，支持滑块、步进器和恢复默认。

`Monokai` 会优先读取真实的 `.terminal` 主题文件。搜索顺序：

1. 环境变量 `MRUN_THEMES_DIR` 指定的目录
2. `~/.config/mrun/themes`
3. App 内置的 `Contents/Resources/Themes`（构建时从仓库 `themes/` 复制）

仓库自带 `themes/Monokai.terminal`。背景透明作用于终端内容及其 5px 内边距，工具栏
保持不透明；终端内容四周不会出现与背景割裂的深色边框。

## 配置

配置文件默认位于 `~/.config/mrun/config.json`，也可以直接编辑。可用
`MRUN_CONFIG_PATH=/tmp/mrun.json` 指定另一份配置。

```json
{
  "version": 1,
  "selectedWorkspaceID": "WORKSPACE-UUID",
  "selectedServiceByWorkspace": {
    "WORKSPACE-UUID": "SERVICE-UUID"
  },
  "terminalTheme": "monokai",
  "terminalBackgroundOpacity": 0.75,
  "terminalFontSize": 12,
  "autoUpdate": true,
  "workspaces": [
    {
      "id": "WORKSPACE-UUID",
      "name": "My Project",
      "services": [
        {
          "id": "SERVICE-UUID",
          "name": "API",
          "directory": "~/Sites/my-project/api",
          "command": "pnpm dev",
          "enabled": true
        }
      ]
    }
  ]
}
```

- `terminalTheme`：`monokai`、`matrix` 或 `system`；旧配置省略时默认 `monokai`。
- `terminalBackgroundOpacity`：可选，范围 `0.15`–`1`；省略时跟随当前主题默认透明度。
- `terminalFontSize`：可选，范围 `10`–`24`，省略时默认 `12`。
- `autoUpdate`：可选，默认 `true`；启动时自动检查新版本并提示更新。设为 `false` 后不再
  自动检查，仍可在「关于 mrun」里手动检查。
- `directory` 支持 `~`；应用内也可用文件夹选择器设置。
- 如果配置文件损坏，原文件会备份为 `config.invalid-时间.json`，再生成可用配置。

服务命令通过 `/bin/zsh -ilc` 执行，能读到 `.zshrc` 中的 `fnm` / `pnpm` 环境。启动前会
关闭 zsh 的 job control，让子进程留在同一个进程组；停止时先发 `SIGTERM`，超时后对
进程组发 `SIGKILL`，所以 `pnpm dev` 派生的 Node 子进程也会一起退出。

## 工作原理

mrun 是 **Multiple Run** 的缩写：把多个需要同时开发的项目和服务，收进一个窗口里跑。
上面是工具栏，下面是真正的终端。

它不启动 `Terminal.app`，也不在终端外面套一层假的日志面板——每个服务都由 SwiftTerm
直接承载一个 PTY，运行你配置的 `pnpm dev`、`pnpm dev:ssl` 或其他命令。因此它既有原生
终端的完整输出和交互，又能像桌面应用一样管理标签、启停、状态和窗口。

## 实现

- `Sources/MRunCore`：配置模型、默认配置、JSON 持久化与容错。
- `Sources/MRunCore/AppMetadata.swift`：版本、版权信息、项目链接与 `version.json` 解析、
  版本号比较。
- `Sources/MRunCore/UpdateInstaller.swift`：更新包 SHA-256 校验、解包、版本与签名验证，
  以及退出后替换应用并重启的辅助脚本。
- `Sources/MRun/TerminalSession.swift`：SwiftTerm PTY、启动、重启、停止、字体应用、
  进程组信号与退出清理。
- `Sources/MRun/TerminalProfile.swift`：解析 Terminal `.terminal` 主题文件。
- `Sources/MRun/TerminalTheme+SwiftTerm.swift`：主题查找、透明度覆盖、`Matrix` 和系统配色。
- `Sources/MRun/ProcessMetrics.swift`：进程组 CPU / 内存 / 进程数 / 监听端口采样与格式化。
- `Sources/MRun/AppModel.swift`：标签、服务选择、会话和配置协调。
- `Sources/MRun/UpdateController.swift`：读取 GitHub Releases 的 `version.json`，启动检查
  并弹窗提示，带下载进度地安装更新，完成后自动重启。
- `Sources/MRun/AboutView.swift`：关于窗口（版本、版权信息、GitHub 地址与更新检查）。
- `Sources/MRun/ContentView.swift`：顶部单行工具栏、终端透明区域与不透明边框布局。
- `Sources/MRun/ConfigEditorView.swift`：设置窗口（标签与服务、终端外观、字体大小、软件更新）。
- `scripts/build-app.sh`：编译 release、组装 `dist/mrun.app`、复制主题并签名。
- `scripts/gen-icon.swift` / `scripts/gen-icon.sh`：生成黑底 Matrix 绿图标与 `.icns`。
- `themes/Monokai.terminal`：随仓库附带的 Monokai 终端主题。

## 测试

```bash
swift test
```

测试覆盖配置往返、旧配置兼容、字号范围校验、主题解析与查找、透明度默认值/覆盖、
损坏配置恢复、进程指标格式化、服务启动/重启/停止、子进程组清理、应用退出统一清理，
以及终端字体大小应用。

后续计划见 [TODO.md](TODO.md)。

## GitHub Actions

- **CI** (`mrun-ci.yml`)：推送到 `main`、Pull Request 或手动触发时，在 `macos-26` 上执行
  `swift test` 和 `./scripts/build-app.sh`，校验 `mrun.app` 签名、图标与内置主题，上传名为
  `mrun-macos-arm64` 的 Artifact，内含：

  ```text
  mrun_v<版本>_macos_arm64.zip
  mrun_v<版本>_macos_arm64.zip.sha256
  ```

- **Release** (`mrun-release.yml`)：推送 `v*` 标签或手动触发并填写 tag 时，测试、构建并
  发布 GitHub Release，附上 `mrun_v<版本>_macos_arm64.zip`（解压得到 `mrun.app`）、校验文件
  和供应用内更新检查使用的 `version.json`：

  ```bash
  git tag v0.1.4
  git push origin v0.1.4
  ```

`version.json` 的地址固定为：

```text
https://github.com/SolidZORO/mrun/releases/latest/download/version.json
```

格式示例：

```json
{
  "version": "0.1.4",
  "tag": "v0.1.4",
  "releasedAt": "2026-12-30T12:00:00Z",
  "downloadURL": "https://github.com/SolidZORO/mrun/releases/download/v0.1.4/mrun_v0.1.4_macos_arm64.zip",
  "releaseURL": "https://github.com/SolidZORO/mrun/releases/tag/v0.1.4",
  "sha256": "…"
}
```
