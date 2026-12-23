# CCUsageWidget

[![CI](https://github.com/biexuxiaoyao/ccusage-widget/actions/workflows/ci.yml/badge.svg)](https://github.com/biexuxiaoyao/ccusage-widget/actions/workflows/ci.yml)

macOS 原生 WidgetKit 桌面小组件：把 [ccusage](https://github.com/ryoppippi/ccusage) 的本地用量（今日 / 周 / 月成本与 tokens、按工具占比）渲染成桌面 / 通知中心卡片。**无常驻进程**——数据由 launchd 定时刷新为本地 JSON，WidgetKit 由系统渲染。

![ccusage 桌面小组件（medium 卡片）](assets/readme-card.png)

*medium 卡片：月/周/日三档汇总 + 按工具份额条；点卡片打开明细窗口（30 天趋势 / 逐日明细）。*

## 特性

- 两种卡片尺寸：small（月成本 + 今日）、medium（月/周/日汇总 + 按工具份额条）
- 明细窗口：三档磁贴、近 30 天费用柱状图（Swift Charts）、按工具占比、逐日明细表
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

```sh
./scripts/package.sh
# xcodegen generate → xcodebuild → 补 plist → 拷贝资源 → ad-hoc 签名
# → 装到 /Applications → 装载 launchd 刷新任务（每 600s）
```

构建后右键桌面 → Edit Widgets → 搜 "ccusage" → 拖入。宿主 app（`/Applications/CCUsageWidget.app`）提供状态窗口，可手动 Refresh。

签名说明：默认 ad-hoc（`CODE_SIGN_IDENTITY="-"`）即可本地运行；需要分发 / 公证时用环境变量 `CCUSAGE_SIGN_IDENTITY` 覆盖。

## 架构

```
ccusage CLI
   │  launchd job 每 600s 运行 scripts/refresh-usage.sh
   ▼
scripts/merge-usage.js  →  usage.json（原子写；真实目录 + 沙箱容器镜像双写）
   │                          │
   ▼                          ▼
WidgetKit extension        宿主 app（状态窗口：数值 + Refresh 按钮）
（桌面/通知中心卡片，只读）
   │  点卡片 widgetURL
   ▼
 ccusage-widget://detail → 明细窗口（30 天趋势 / 按工具占比 / 逐日明细）
```

## 数据与隐私

- 数据文件：`~/Library/Application Support/CCUsageWidget/usage.json`（launchd 写入；沙箱 extension 读自己容器内的镜像副本，`refresh-usage.sh` 负责双写）
- 全部处理在本机完成：本地 CLI 产出 JSON → 脚本落盘 → WidgetKit 只读。无网络服务、无凭证存储
- 刷新日志：`~/Library/Logs/ccusage-widget-refresh.{log,err.log}`

## 贡献

见 [CONTRIBUTING.md](CONTRIBUTING.md)。流程：fork → 分支 → `./scripts/package.sh` 构建 + 单元测试 → PR。

## 开源

本项目以 [MIT License](LICENSE) 开源。

- [贡献指南](CONTRIBUTING.md) · [安全政策](SECURITY.md) · [AI 协作政策](AI_POLICY.md)
- [变更日志](CHANGELOG.md) · [Agent 工程指令](AGENTS.md)

## Star History

如果这个项目帮到了你，欢迎点个 Star ⭐

<a href="https://www.star-history.com/#biexuxiaoyao/ccusage-widget&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date" />
  </picture>
</a>
