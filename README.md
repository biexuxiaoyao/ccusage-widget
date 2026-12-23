# CCUsageWidget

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
- node 与 `ccusage` 在 PATH（数据刷新脚本用）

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

## 已知坑

改动相关模块前必读；每条都是实际踩过的：

- **widget extension 必须带 sandbox entitlement**：pkd 硬性要求，缺 `com.apple.security.app-sandbox` 时 pluginkit 静默跳过、gallery 不枚举（排查：`log show --last 5m | grep pkd`）。ad-hoc 签名即可过枚举。
- **沙箱内 `applicationSupportDirectory` 指向 extension 自己的容器**，与 launchd job 写的真实路径不同：数据文件必须双写（真实目录 + `~/Library/Containers/<ext-id>/...` 镜像），widget 读容器副本。
- **xcodegen 2.49 会吞掉自定义 info plist 里的 `NSExtension` dict**：`package.sh` 构建后用 `plutil -insert` 补回 `NSExtensionPointIdentifier = com.apple.widgetkit-extension`，否则 gallery 不认 extension。
- **宿主 app bundle id 必须是 extension bundle id 的前缀**（xcodebuild `ValidateEmbeddedBinary` 强制）。已放置的桌面卡片跟 extension id 走，改 host id 比改 extension id 安全。
- **widget 表面里 Material 会盖在内容上面**：内嵌面板 / 圆钮用 `Color.primary.opacity(...)` + 0.5pt hairline 描边，明暗自适应且保证对比。
- **全部 UI 文案走 Core 里的 `localized(_:)`**：`String(localized:)` 跨 SDK 可用性不稳；`.strings` 在 `Localization/<lang>.lproj/`，`package.sh` 构建后拷入两个 bundle。
- **强制重载 timeline 前先 `pkill -f CCUsageWidgetExtension`**：暖进程会持有旧二进制镜像，timeline 重载复用暖进程时归档旧视图。
- **宿主 app 需装在 `/Applications`**：WidgetKit gallery 会跳过其他目录下宿主 app 的 widget extension（实测于 macOS 26）。

## 从零添加一个 macOS 桌面小组件（通用清单）

1. **数据层先行**：launchd job + CLI 产出 JSON（原子写）；沙箱 extension 需要双写真实目录与容器镜像。
2. **工程**：xcodegen 三 target（共享库 + app + app extension）；app target 要 `GENERATE_INFOPLIST_FILE: YES`；extension info plist 必须含 `NSExtension.NSExtensionPointIdentifier`（xcodegen 会吞，构建后补回）。
3. **签名**：extension 必须带 `com.apple.security.app-sandbox` entitlement，否则 gallery 静默跳过；ad-hoc 签名即可。
4. **安装**：放 `/Applications` + `lsregister -f`。
5. **验证三层**：pkd 日志（枚举是否被拒）→ `pluginkit -mAvvv`（是否进名单）→ Edit Widgets gallery（是否可添加）。
6. **添加**：右键桌面 → Edit Widgets → 拖入。

## 贡献

见 [CONTRIBUTING.md](CONTRIBUTING.md)。流程：fork → 分支 → `./scripts/package.sh` 构建 + 单元测试 → PR。

## 开源

本项目以 [MIT License](LICENSE) 开源。

- [贡献指南](CONTRIBUTING.md) · [安全政策](SECURITY.md) · [AI 协作政策](AI_POLICY.md)
- [变更日志](CHANGELOG.md) · [Agent 工程指令](AGENTS.md)
