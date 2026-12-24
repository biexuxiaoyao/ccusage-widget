# CCUsageWidget

[English](README.en.md) | 简体中文

[![CI](https://github.com/biexuxiaoyao/ccusage-widget/actions/workflows/ci.yml/badge.svg)](https://github.com/biexuxiaoyao/ccusage-widget/actions/workflows/ci.yml)

macOS 原生 WidgetKit 桌面小组件：把 [ccusage](https://github.com/ryoppippi/ccusage) 的本地用量（今日 / 周 / 月成本与 tokens、按工具占比）渲染成桌面 / 通知中心卡片。**无常驻进程**——数据由 launchd 定时刷新为本地 JSON，WidgetKit 由系统渲染。

![ccusage 桌面小组件（medium 卡片）](assets/readme-card.png)

*medium 卡片：月/周/日三档汇总 + 按工具份额条；点卡片打开明细窗口（7/30/90 天可选趋势 / 逐日明细）。*

**界面一览**

| 状态窗口 | 明细窗口 | 隐私模式 | 深色模式 | 桌面卡片（medium） | 桌面卡片（small） |
| --- | --- | --- | --- | --- | --- |
| ![状态窗口](assets/screenshots/status-window.png) | ![明细窗口](assets/screenshots/detail-window.png) | ![隐私模式金额打码](assets/screenshots/status-privacy-on.png) | ![深色模式状态窗口](assets/screenshots/status-window-dark.png) | ![桌面 medium 卡片](assets/screenshots/desktop-medium.png) | ![桌面 small 卡片](assets/screenshots/desktop-small.png) |
| 月/周/日汇总与刷新入口 | 7/30/90 天范围可选趋势图、按工具占比、逐日明细 | 屏幕共享时金额打码（••••），tokens 保留 | 跟随系统外观（自动外观时由系统计划切换） | 三周期行 + 按工具面板，桌面活数据 | 月金额大字 + 今日行，stale 档新鲜度内联标题行，桌面活数据 |

## 特性

- 两种卡片尺寸：small（月成本 + 今日）、medium（月/周/日汇总 + 按工具份额条）
- 明细窗口：三档磁贴、费用柱状图（Swift Charts，7/30/90 天范围可选）、按工具占比、逐日明细表
- 隐私模式：屏幕共享时金额打码（••••）、tokens 保留，状态窗一键切换
- 自定义刷新周期：60–1440 分钟可配（状态窗改，默认 600；launchd 任务自动重写重注册）
- 卡内一键刷新（App Intents）；点卡片深链直达明细窗口
- 中 / 英双语，随系统语言渲染
- 数据与终端 `ccusage` 同口径（本地读取，无网络上传、无账号）

## 要求

- macOS 14+（卡内交互按钮需要；开发环境 Xcode 16+）
- [xcodegen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）
- node（数据刷新脚本用）
- [ccusage](https://github.com/ryoppippi/ccusage) —— **前置数据引擎**，本小组件的全部用量数据由它产出：

  ```sh
  npm install -g ccusage   # 或 pnpm / bun / brew，确保 ccusage 在 PATH
  ccusage daily --json     # 验证：能输出 JSON 即可
  ```

## 构建与安装

### 贡献者验证路径（不改动系统）

只验证代码能编译、测试能通过，用三件套——不写 `/Applications`、不注册 launchd：

```sh
./scripts/doctor.sh    # 环境诊断（只读）：工具链 / node / ccusage / launchd / 数据文件，逐项 OK/WARN/FAIL
./scripts/build.sh     # 纯构建：xcodegen generate + xcodebuild → build/（日志 /tmp/ccusage-widget-build.log）
./scripts/test.sh      # Swift 单测（Tests/CCUsageCoreTests）+ node 契约测试（scripts/*.test.js）
```

### 安装到本机

Homebrew（免构建，推荐普通用户）：

```sh
brew tap biexuxiaoyao/tap
brew install --cask biexuxiaoyao/tap/ccusage-widget
```

需要 Node.js 与 ccusage（`npm install -g ccusage`）；Homebrew 7+ 首次 tap 后如提示未信任，执行 `brew trust biexuxiaoyao/tap`。cask 会自动注册 launchd 刷新任务（默认每 600 分钟，状态窗可改），卸载用 `brew uninstall --cask biexuxiaoyao/tap/ccusage-widget`（加 `--zap` 连刷新日志一并删除）。

Release zip 为 ad-hoc 签名、**未公证**：macOS 首开如拦截，右键 `/Applications/CCUsageWidget.app` → 打开一次即可（DMG / 源码路径同理）。

cask 与 `scripts/install.sh` 共用同一 app 路径（`/Applications/CCUsageWidget.app`）与同一 launchd 任务（`com.xuyao.ccusage-widget.refresh`），两条通道互相覆盖，建议选定其一：`brew install` 后再跑 `install.sh` 会替换 app 但 brew 回执仍在（`brew info` 仍显示已安装）；`brew uninstall --cask` 同样会移除 install.sh 安装的 app；`install.sh` 重装会把自定义刷新周期重置回默认 600 分钟（`doctor.sh` 会 WARN 提示不一致）；`brew uninstall --cask` 还会连带删除 LaunchAgents plist——卸载后重跑 `install.sh` 即恢复刷新任务。

也可以直接从 GitHub Releases 下载 DMG（`CCUsageWidget-<版本>-macOS.dmg`）：打开后把 `CCUsageWidget.app` 拖进 `Applications` 即完成安装，配套 `.sha256` 文件用于校验完整性。

从源码安装（贡献者路径）：

```sh
./scripts/build.sh      # 先构建（install.sh 依赖其产物）
./scripts/install.sh    # 补 plist/资源 → ad-hoc 签名 → 装到 /Applications → 注册 launchd 刷新任务（默认每 600 分钟，状态窗可改）
```

一步到位的组合入口（= `build.sh` + `install.sh`，行为向后兼容）：

```sh
./scripts/package.sh
```

卸载（停 launchd 任务、删 plist 与 `/Applications/CCUsageWidget.app`，支持 `--dry-run` 预览）：

```sh
./scripts/uninstall.sh
```

安装后右键桌面 → Edit Widgets → 搜 "ccusage" → 拖入。宿主 app（`/Applications/CCUsageWidget.app`）提供状态窗口，可手动 Refresh。

签名说明：默认 ad-hoc（`CODE_SIGN_IDENTITY="-"`）即可本地运行；需要分发 / 公证时用环境变量 `CCUSAGE_SIGN_IDENTITY` 覆盖。

排障见 [docs/troubleshooting.md](docs/troubleshooting.md)；数据文件字段契约见 [docs/data-contract.md](docs/data-contract.md)。

## 架构

```
ccusage CLI
   │  launchd job 按周期运行 scripts/refresh-usage.sh（默认 600 分钟，可配）
   ▼
scripts/merge-usage.js  →  usage.json（原子写；真实目录 + 沙箱容器镜像双写）
   │                          │
   ▼                          ▼
WidgetKit extension        宿主 app（状态窗口：数值 + Refresh 按钮）
（桌面/通知中心卡片，只读）
   │  点卡片 widgetURL
   ▼
  ccusage-widget://detail → 明细窗口（7/30/90 天可选趋势 / 按工具占比 / 逐日明细）
```

## 数据与隐私

- 数据文件：`~/Library/Application Support/CCUsageWidget/usage.json`（launchd 写入；沙箱 extension 读自己容器内的镜像副本，`refresh-usage.sh` 负责双写）
- 全部处理在本机完成：本地 CLI 产出 JSON → 脚本落盘 → WidgetKit 只读。无网络服务、无凭证存储
- 刷新日志：`~/Library/Logs/ccusage-widget-refresh.{log,err.log}`
- 刷新周期：状态窗可自定义后台刷新间隔（60–1440 分钟，默认 600；存于同目录 `settings.json`，改动后 launchd 任务自动重写并重注册）

## 成本统计口径

卡片上的金额是 **参考成本**，与以下两个概念相互独立，不要混读：

- **≠ 订阅账单实付**：订阅（如 Claude Pro / Max）按月固定扣费，不按 token 计价；这里显示的不是账单金额。
- **≠ 订阅额度余额**：订阅套餐的用量额度（如时间窗口限额）是另一套计量，本组件不读取它。
- **= API 等价成本**：由 [ccusage](https://github.com/ryoppippi/ccusage) 按各模型的 API 定价把 token 用量折算成美元——即"如果按 API 单价付费大约值多少"。

其他口径要点：

- 统计周期以本机时区为准（"今日"按本地日历日校验；周 / 月周期由 ccusage 按本地日历切分）。
- 未定价（unpriced）的模型 token 计入数量，但成本按 0 计。
- 数据完全在本机产生与存储，无上传。

字段级定义（`usage.json` / `refresh-state.json`）见 [docs/data-contract.md](docs/data-contract.md)。

## 致谢 / Acknowledgements

- 数据来源与统计口径来自上游项目 [ccusage](https://github.com/ryoppippi/ccusage)（MIT），本组件不重新实现计价逻辑。
- 本项目在其之上附加的价值：launchd 定时缓存（免每次渲染跑 CLI）、真实目录 + 沙箱容器双写、WidgetKit 桌面卡片渲染、中 / 英双语本地化。

## 贡献

见 [CONTRIBUTING.md](CONTRIBUTING.md)。流程：fork → 分支 → `./scripts/doctor.sh` → `./scripts/build.sh` → `./scripts/test.sh` 验证 → PR。

## 开源

本项目以 [MIT License](LICENSE) 开源。

- [贡献指南](CONTRIBUTING.md) · [安全政策](SECURITY.md) · [AI 协作政策](AI_POLICY.md)
- [变更日志](CHANGELOG.md) · [Agent 工程指令](AGENTS.md)
- [数据契约](docs/data-contract.md) · [排障指南](docs/troubleshooting.md)

## Star History

如果这个项目帮到了你，欢迎点个 Star ⭐

<a href="https://www.star-history.com/#biexuxiaoyao/ccusage-widget&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date" />
  </picture>
</a>
