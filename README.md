<p align="center">
  <img src="Support/AppIcon.png" width="120" alt="mrun app icon">
</p>

<h1 align="center">mrun</h1>

<p align="center"><strong>Multiple Run</strong> — macOS 多项目一键运行终端</p>

<p align="center">
  <a href="https://github.com/SolidZORO/mrun/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/SolidZORO/mrun?label=download&color=00b341&cacheSeconds=300"></a>
  <a href="https://github.com/SolidZORO/mrun/actions/workflows/mrun-ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/SolidZORO/mrun/mrun-ci.yml?label=CI"></a>
</p>

适合这样的日常：一个仓库里有 `web`、`api`、`admin` 好几个端，再加上别的项目，
以前要开三个 Terminal 窗口来回切，现在只需要一个 `mrun.app`。

mrun 是 **Multiple Run** 的缩写：把多个需要同时开发的项目和服务，收进一个窗口里跑。
上面是工具栏，下面是真正的终端。

## 预览

![mrun 运行多个项目](assets/images/v0.1.3/1_run.png?v=2)

![mrun 设置与终端外观](assets/images/v0.1.3/2_setting.png?v=2)

## 功能

### 项目与运行

- **多标签、多服务**：一个标签对应一组项目 / 服务，标签之间独立运行，各自保留终端输出。
- **勾选即运行**：勾选某个服务立即启动，取消勾选立即停止；启动时只拉起已勾选的服务。
- **一键控制**：工具栏最左侧三个图标按钮分别是启动、重启、停止，作用于当前标签已勾选的服务。
- **关闭即清理**：退出应用会向所有服务进程组发送 `SIGTERM`，超时后 `SIGKILL`，不留后台
  `pnpm` / Node 子进程。
- **自动记忆**：标签、服务目录、命令、环境变量、勾选状态、当前选中的标签与服务都保存在
  `~/.config/mrun/config.json`，分列模式也会记住，下次打开继续使用。
- **项目管理**：设置里可拖拽调整项目标签与服务顺序；支持复制项目、导入 / 导出配置 JSON。
- **从目录导入**：选择已有项目目录后自动读取 `package.json` 的 scripts，可多选导入为服务，
  并自动识别 `pnpm` / `yarn` / `bun` / `npm` 生成启动命令。
- **默认命令与环境变量**：项目可设置默认命令，服务命令留空时自动继承；支持项目级与服务级
  环境变量，服务级优先，`~` 会自动展开。
- **启动时自动运行**：可选开启，应用启动后自动拉起上次勾选的服务；默认只恢复标签和勾选状态。

### 终端体验

- **真实终端**：每个服务由 SwiftTerm 直接承载一个 PTY，支持完整输出、交互和颜色。
- **终端内查找**：`⌘F` 打开查找条，支持上一个 / 下一个匹配与区分大小写。
- **清屏与右键菜单**：`⌘K` 清屏；右键可复制、粘贴、全选、查找、清屏、复制服务日志、
  在 Finder 中打开服务目录。
- **终端外观**：`设置 → 终端外观` 里可以选配色主题、调背景不透明度和字体大小。内置
  `Monokai`、`Matrix` 和 `跟随系统`，支持导入 Terminal `.terminal` 与 iTerm2 `.itermcolors`
  主题，也可以在内置编辑器中自定义 ANSI 配色。
- **字体设置**：字体家族（仅等宽字体）、5–20 pt 字号（默认 12 pt）、行高、字距和连字开关，
  保存后立即应用到所有终端。
- **日志与剪贴板**：可把终端输出保存到 `~/Library/Logs/mrun/`，一键复制当前服务日志；
  支持选中即复制、粘贴前确认。
- **透明只作用于终端内容**：终端背景可透明透出后面的窗口，但工具栏、四周 5px 留白和
  圆角跟随同一终端底色；5px 留白属于终端内边距，不会出现割裂的深色边框。

### 状态与运维

- **单行实时状态**：顶部一行显示运行状态、PID、运行时长、进程组内进程数、CPU、内存、
  监听端口和项目目录；每 2 秒刷新一次。点击端口可直接在浏览器打开
  `http://localhost:<端口>`。
- **进程树**：点击进程数查看当前服务的进程树（PID、父 PID、CPU、内存与命令）。
- **资源曲线与告警**：点击 CPU 查看历史占用曲线；可在设置里调整 CPU / 内存阈值，超过阈值
  时发送系统通知。
- **健康检查**：可选在端口出现后自动打开浏览器；服务异常退出时发送系统通知。
- **端口冲突提示**：输出里出现 `EADDRINUSE` 等端口占用信息时，状态区会显示冲突端口。
- **分列视图**：标签栏右侧的分列按钮可在「竖排 / 横排 / 默认单屏」之间切换，把当前项目的
  多个服务（如 Admin / API / H5）同时列在一个窗口里；每个分栏四周保留 5px 留白，点击分栏
  任意位置即可选中对应服务，分列模式会被记住。
- **多窗口与菜单栏**：右键项目标签可在新窗口打开独立工作区；可选开启菜单栏常驻模式。

### 更新与界面

- **自动更新**：默认开启。启动时及每隔数小时读取 GitHub Releases 的 `version.json`，
  发现新版本会弹窗展示 Release Notes；点击「立即更新」后显示下载进度，支持取消、继续、
  重试与断点续传，校验 SHA-256、替换应用并重启，重启后恢复更新前正在运行的服务。
  点击「稍后」本次不再打扰；点击「不再提醒」会关闭 `设置 → 软件更新` 里的自动更新开关。
- **更新记录**：`设置 → 软件更新` 展示上次检查时间与更新日志；应用菜单里也可手动检查更新。
- **快捷键**：内置常用快捷键，并可在 `设置 → 快捷键` 里自定义、单项重置或全部重置，
  重复绑定会提示冲突。
- **中英文界面**：`设置 → 通用` 可切换简体中文 / English。
- **关于 mrun**：应用菜单「关于 mrun」显示版本号、版权信息和项目 GitHub 地址。
- **原生、轻量**：SwiftUI + SwiftTerm，无 Electron、无 WebView；打包产物就是 `mrun.app`。

## 下载

前往 [GitHub Releases](https://github.com/SolidZORO/mrun/releases/latest) 下载最新版本，
文件名为 `mrun_v<版本>_macos_arm64.zip`（例如 `mrun_v0.1.5_macos_arm64.zip`），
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

1. 顶部标签代表一组项目。点 `+` 添加标签，点齿轮进入设置；右键标签可复制项目、
   在新窗口打开、编辑或关闭。
2. 每个服务前有复选框和状态点：
   - 勾选会立即启动该服务，取消勾选会停止它。
   - 点服务名称会把下方终端切换到该服务；其他服务仍在后台继续运行。
3. 工具栏左侧三个图标按钮：
   - `▶` 启动当前标签里已勾选但尚未运行的服务。
   - `↻` 重启当前标签里已勾选的服务。
   - `■` 停止当前标签里的全部服务。
4. 点击齿轮进入设置。默认停在当前标签的编辑页（标签名称自动获得焦点），
   左侧可切换「通用」「快捷键」「终端外观」「软件更新」以及各项目与服务。
5. 关闭主窗口即退出应用，并清理全部服务进程；开启「菜单栏常驻」后可从菜单栏控制。

首次启动会自动创建 `~/.config/mrun/config.json`，并生成一个可编辑的示例配置；
在设置里把项目目录和启动命令改成自己的即可。

顶部右侧状态区始终只有一行。运行中显示状态、`PID`、运行时长、进程数、CPU、内存、
监听端口和项目目录；目录过长时可悬停查看完整路径，终端输出区域会保留完整宽度。

### 快捷键

- `⌘R`：启动当前项目
- `⇧⌘R`：重启当前项目
- `⌘.`：停止当前项目
- `⌘N`：新建项目标签
- `⌘W`：关闭当前标签
- `⇧⌘[` / `⇧⌘]`：上一个 / 下一个标签
- `⌘1` … `⌘9`：切换到对应服务
- `⌘\`：切换分列（竖排 → 横排 → 关闭）
- `⌘F`：终端内查找
- `⌘K`：清屏
- `⌥⌘L`：复制当前服务日志
- `⌘,`：打开设置

以上快捷键都可以在 `设置 → 快捷键` 中修改。

## 终端外观

主题、透明度、字体和终端行为都只在 `设置 → 终端外观` 里调整，不会占用主界面。

- **配色主题**：`跟随系统`、`Monokai`、`Matrix`、`自定义`。
- **背景不透明度**：范围 15%–100%；`terminalBackgroundOpacity` 省略时跟随主题默认值，
  例如 `Monokai.terminal` 自带 75% 透明度。
- **字体**：字体家族（仅等宽字体）、字号 5–20 pt（默认 12 pt）、行高 0.8–2.0、
  字距 -1–4、连字开关。
- **终端选项**：选中即复制、粘贴确认、保存终端输出到日志文件。

`Monokai` 会优先读取真实的 `.terminal` 主题文件。搜索顺序：

1. 环境变量 `MRUN_THEMES_DIR` 指定的目录
2. `~/.config/mrun/themes`
3. App 内置的 `Contents/Resources/Themes`（构建时从仓库 `themes/` 复制）

仓库自带 `themes/Monokai.terminal`。在设置里导入的 `.terminal` / `.itermcolors` 主题会复制到
`~/.config/mrun/themes`；自定义主题保存为 `Custom.itermcolors`。背景透明作用于终端内容及其
5px 内边距，工具栏保持不透明；终端内容四周不会出现与背景割裂的深色边框。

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
  "terminalFontFamily": "JetBrainsMono-Regular",
  "terminalLineHeight": 1.0,
  "terminalLetterSpacing": 0,
  "terminalLigatures": true,
  "copyOnSelect": false,
  "pasteConfirmation": false,
  "terminalLoggingEnabled": false,
  "splitMode": "off",
  "autoUpdate": true,
  "autoStartOnLaunch": false,
  "autoOpenBrowserOnPort": false,
  "notifyOnCrash": true,
  "resourceAlertsEnabled": true,
  "cpuAlertThreshold": 90,
  "memoryAlertThresholdMB": 2048,
  "showMenuBarIcon": false,
  "language": "zh-Hans",
  "shortcutOverrides": {},
  "workspaces": [
    {
      "id": "WORKSPACE-UUID",
      "name": "My Project",
      "defaultCommand": "pnpm dev",
      "environment": [
        { "key": "NODE_ENV", "value": "development", "enabled": true }
      ],
      "services": [
        {
          "id": "SERVICE-UUID",
          "name": "API",
          "directory": "~/Sites/my-project/api",
          "command": "pnpm dev",
          "enabled": true,
          "environment": [
            { "key": "PORT", "value": "9955", "enabled": true }
          ]
        }
      ]
    }
  ]
}
```

- `terminalTheme`：`monokai`、`matrix`、`system` 或 `custom`；旧配置省略时默认 `monokai`。
- `customThemeFile`：`custom` 主题使用的 `.itermcolors` 路径。
- `terminalBackgroundOpacity`：可选，范围 `0.15`–`1`；省略时跟随当前主题默认透明度。
- `terminalFontSize`：可选，范围 `5`–`20`，省略时默认 `12`。
- `terminalFontFamily`：可选，字体 PostScript 名称；省略时使用系统等宽字体。
- `terminalLineHeight`：可选，范围 `0.8`–`2.0`，默认 `1.0`。
- `terminalLetterSpacing`：可选，范围 `-1`–`4`，默认 `0`。
- `autoStartOnLaunch`：可选，默认 `false`；开启后启动时自动运行已勾选的服务。
- `autoUpdate`：可选，默认 `true`；启动时自动检查新版本并提示更新。设为 `false` 后不再
  自动检查，仍可手动检查。
- `workspaces[].defaultCommand`：服务命令留空时使用的默认命令。
- `environment`：项目级与服务级环境变量，服务级覆盖项目级；`~` 只在值以 `~/` 开头时展开。
- `shortcutOverrides`：自定义快捷键，键为动作名，值为 `{ "key": "r", "modifiers": ["command"] }`。
- `directory` 支持 `~`；应用内也可用文件夹选择器设置。
- 如果配置文件损坏，原文件会备份为 `config.invalid-时间.json`，再生成可用配置。

服务命令通过 `/bin/zsh -ilc` 执行，能读到 `.zshrc` 中的 `fnm` / `pnpm` 环境。启动前会
关闭 zsh 的 job control，让子进程留在同一个进程组；停止时先发 `SIGTERM`，超时后对
进程组发 `SIGKILL`，所以 `pnpm dev` 派生的 Node 子进程也会一起退出。

## 工作原理

它不启动 `Terminal.app`，也不在终端外面套一层假的日志面板——每个服务都由 SwiftTerm
直接承载一个 PTY，运行你配置的 `pnpm dev`、`pnpm dev:ssl` 或其他命令。因此它既有原生
终端的完整输出和交互，又能像桌面应用一样管理标签、启停、状态和窗口。

## 实现

- `Sources/MRunCore`：配置模型、默认配置、JSON 持久化与容错、快捷键、环境变量、
  `package.json` scripts 识别、ANSI 文本处理、资源告警等核心逻辑。
- `Sources/MRunCore/AppMetadata.swift`：版本、版权信息、项目链接与 `version.json` 解析、
  版本号比较。
- `Sources/MRunCore/UpdateInstaller.swift`：更新包 SHA-256 校验、解包、版本与签名验证，
  以及退出后替换应用并重启的辅助脚本。
- `Sources/MRun/TerminalSession.swift`：SwiftTerm PTY、启动、重启、停止、字体应用、
  进程组信号与退出清理、搜索、日志、端口冲突与资源告警。
- `Sources/MRun/TerminalExtras.swift`：终端视图扩展、粘贴确认与系统通知。
- `Sources/MRun/TerminalProfile.swift`：解析 Terminal `.terminal` 与 iTerm2 `.itermcolors`
  主题文件，并编码自定义主题。
- `Sources/MRun/TerminalTheme+SwiftTerm.swift`：主题查找、透明度覆盖、`Matrix`、自定义
  主题和系统配色。
- `Sources/MRun/ProcessMetrics.swift`：进程组 CPU / 内存 / 进程数 / 进程树 / 监听端口采样。
- `Sources/MRun/AppModel.swift`：标签、服务选择、会话和配置协调。
- `Sources/MRun/UpdateController.swift`：读取 GitHub Releases 的 `version.json`，启动检查
  并展示 Release Notes，带进度、取消、重试与断点续传地安装更新，完成后自动重启。
- `Sources/MRun/AboutView.swift`：关于窗口（版本、版权信息、GitHub 地址与更新检查）。
- `Sources/MRun/ContentView.swift`：顶部单行工具栏、终端透明区域、分列视图与更新进度条。
- `Sources/MRun/ConfigEditorView.swift`：设置窗口（通用、快捷键、终端外观、软件更新、
  项目与服务）。
- `scripts/build-app.sh`：编译 release、组装 `dist/mrun.app`、复制主题并签名。
- `scripts/gen-icon.swift` / `scripts/gen-icon.sh`：生成黑底 Matrix 绿图标与 `.icns`。
- `themes/Monokai.terminal`：随仓库附带的 Monokai 终端主题。

## 测试

```bash
swift test
```

测试覆盖配置往返与旧配置兼容、快捷键与冲突检测、环境变量合并、`package.json` scripts
识别、ANSI 文本与端口冲突检测、资源告警、主题解析与 iTerm2 往返、透明度默认值/覆盖、
进程指标、服务启动/重启/停止与子进程组清理，以及更新检查、稍后提醒、不再提醒、下载进度、
取消 / 重试和更新日志状态流转。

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
  git tag -a v0.1.5 -m "本次更新内容"
  git push origin v0.1.5
  ```

`version.json` 的地址固定为：

```text
https://github.com/SolidZORO/mrun/releases/latest/download/version.json
```

格式示例：

```json
{
  "version": "0.1.5",
  "tag": "v0.1.5",
  "releasedAt": "2026-12-30T12:00:00Z",
  "notes": "本次更新内容",
  "downloadURL": "https://github.com/SolidZORO/mrun/releases/download/v0.1.5/mrun_v0.1.5_macos_arm64.zip",
  "releaseURL": "https://github.com/SolidZORO/mrun/releases/tag/v0.1.5",
  "sha256": "…"
}
```

`notes` 取自标签注解；如果标签注解为空或只有 `mrun vX.Y.Z`，则回退到对应提交的说明。
