# CCUsageWidget — 独立于 Raycast 的 ccusage 桌面小组件

macOS 原生 WidgetKit 小组件：把 `ccusage` 的本地 agent 用量（today / week / month 成本与 tokens、分 agent 占比）渲染成桌面 / 通知中心卡片。**0 常驻进程**（WidgetKit 由系统渲染），与 Raycast、basalt-raycast 扩展完全解耦。

![ccusage 桌面小组件（medium 卡片）](assets/readme-card.png)

*medium 卡片：月/周/日三档汇总 + 按工具份额条，点卡片打开明细窗口（30 天趋势 / 逐日明细）。*

## 架构

```
ccusage CLI (20.1.4, ~/.npm-global/bin/ccusage)
   │  launchd job 每 600s 运行 scripts/refresh-usage.sh
   │  （daily/weekly/monthly --json + monthly --by-agent + daily --last 7/30）
   ▼
scripts/merge-usage.js  →  ~/Library/Application Support/CCUsageWidget/usage.json（原子写）
   │                          │
   ▼                          ▼
WidgetKit extension        状态 app（CCUsageWidget 主窗口：数值 + Refresh now 按钮）
（桌面/通知中心卡片，只读）
   │  点卡片 widgetURL
   ▼
 ccusage-widget://detail → 详情窗口（30 天趋势图 / 按工具占比 / 逐日明细）
```

- 数据引擎 = ccusage（与终端同口径；unpriced 模型不计成本）。
- launchd label：`com.xuyao.ccusage-widget.refresh`，plist 在 `~/Library/LaunchAgents/`，日志在 `~/Library/Logs/ccusage-widget-refresh.{log,err.log}`。
- 小组件两种尺寸：`ccusage usage`（small：月成本大字 + today）、`ccusage usage (detail)`（medium：月/周/日 + 分 agent 列表）。

## 构建与安装

```sh
./scripts/package.sh   # xcodegen generate → xcodebuild → 补 plist → 塞脚本进 Resources → ad-hoc 签名 → 装到 ~/Applications → 装载 launchd job
```

依赖：Xcode 26.x、xcodegen（`brew install xcodegen`）、node（merge 脚本用）、ccusage 在 PATH。

安装位置必须是 `/Applications/CCUsageWidget.app`（`package.sh` 已固化）：本机实测 WidgetKit gallery 会跳过 `~/Applications` 下宿主 app 的 widget extension。状态 app 可看同一份数据并手动 Refresh。

添加小组件到桌面：右键桌面 → Edit Widgets → 搜 "ccusage" → 拖入。

## 已知坑（勿回退）

- **pluginkit/pkd 要求 extension 必须带 sandbox entitlement**：`pkd` 日志 `rejecting; Ignoring mis-configured plugin …: plug-ins must be sandboxed` 是"gallery 里看不到小组件"的根因。widget extension 必须签上 `com.apple.security.app-sandbox`（`Config/WidgetExtension.entitlements`，`package.sh` 用 `--entitlements` 传入），否则 pluginkit 静默跳过、gallery 不枚举。排查命令：`log show --last 5m | grep pkd`。签名身份与此无关：ad-hoc 与 Apple Development 身份都能过枚举（实测），`package.sh` 默认 ad-hoc 以免重建时弹登录钥匙串密码框；需要分发/公证时用 `CCUSAGE_SIGN_IDENTITY` 覆盖。
- **沙箱内 `applicationSupportDirectory` 解析到 extension 自己的容器**（`~/Library/Containers/<ext-id>/Data/...`），与 launchd job 写的真实路径不同：`refresh-usage.sh` 双写两处（真实目录 + 容器镜像），widget 读容器副本、状态 app 读真实目录。
- **xcodegen 2.49 会吞掉自定义 info plist 里的 `NSExtension` dict**：`package.sh` 在构建后用 `plutil -insert` 补回 `NSExtensionPointIdentifier = com.apple.widgetkit-extension`，否则 widget gallery 不认这个 extension。
- xcodegen 的 target 级 `resources:` 键在本版本是 unknown key（被忽略），脚本改由 `package.sh` 构建后 `cp` 进 `Contents/Resources/`。
- app target 需要 `GENERATE_INFOPLIST_FILE: YES`，否则 xcodebuild 报 "does not have an Info.plist file"。
- ad-hoc 签名（`CODE_SIGN_IDENTITY="-"`）本地可运行；系统日志里 amfid 的 "adhoc signed" 提示属正常。
- WidgetKit 刷新节奏系统控制（timeline policy `.after(+300s)` 只是请求）；数据新鲜度上限 = launchd 的 600s。
- `ccusage` 无 `version` 子命令；版本看 `node -e "require('~/.npm-global/lib/node_modules/ccusage/package.json').version"`。
- **`containerBackground(_:for:)` 有两个重载**：View 参数版要求 `ShapeStyle`；自定义背景 View 必须用闭包版 `.containerBackground(for: .widget) { MyView() }`，否则编译报 "requires that … conform to 'ShapeStyle'"。
- **`String(localized:)` 跨 SDK 可用性不稳**：统一用 Core 里的 `localized(_:)`（NSLocalizedString + Bundle.main，渲染方 bundle 自动选中）；`.strings` 用 `Localization/<lang>.lproj/` 目录、`package.sh` 构建后拷进 app 与 appex 两个 bundle（xcodegen 忽略 `resources:`）。
- **桌面小组件上的物理点击无法用 cua 坐标点击验证**：桌面层挂在 Dock 进程的全屏窗口上，而连接级 app handle 第二次 `getApp` 同 pid 会报 STALE_APP（handle 只能靠同程序内变量复用）；坐标点击又必须落在所选窗口截图范围内。卡内按钮的最终点按确认留给用户手势。
- **AppShortcutsProvider 注册的快捷指令可能不立即出现在 `shortcuts list`**（app 启动/系统索引延迟）；不影响卡内 `Button(intent:)` 的分发。
- **widget 表面里 Material 会盖在内容上面**（macOS 26 桌面 surface 实测：`.ultraThinMaterial` 面板变空灰块、`.thinMaterial` 圆钮盖住 SF Symbol）：卡内内嵌面板/圆钮改用 `Color.primary.opacity(0.055/0.10)` + 0.5pt hairline 描边，明暗自适应且保证对比。
- **`reloadTimelines` 必须由带 appex 依赖的进程发出**：无 bundle 的 CLI（`swift -e`）调它报 `ChronoCoreErrorDomain Code=27`；状态 app 的 refresh 与卡内 intent 都在 app 进程内 reload，正确。
- **重建后暖 extension 进程持有旧二进制镜像**：timeline 重载会复用暖进程、归档旧视图。强制重载前先 `pkill -f CCUsageWidgetExtension`，让 WidgetKit 拉新进程。
- **`open -a` 启动宿主 app 会触发一次 timeline 重载**；外观切换只重绘系统玻璃、**不重跑视图栅格**（明暗下视图配色由 surface 决定，系统日历/天气小组件同样表现）——明暗差异体现在玻璃背景上。
- **app bundle id 必须是 extension bundle id 的前缀**（`com.xuyao.ccusage-widget` vs `com.xuyao.ccusage-widget.widget`）：xcodebuild 的 `ValidateEmbeddedBinary` 用 `embeddedBinaryValidationUtility` 强制 parent/child 前缀规则，host app 叫 `…widget.app` 时构建直接失败。改 host id 比改 extension id 安全（桌面已放置的卡片跟 extension id 走）。
- **桌面卡片的宿主窗口挂在通知中心进程**（`CGWindowListCopyWindowInfo` 里 owner=通知中心、name=widget 显示名、layer 为很负的桌面层）：cua 窗口定向点击必须选中**这个**窗口；点 Dock 进程的全屏桌面窗口只会落到卡片背后的桌面。

## 应用图标（2026-12-24）

- **生成**：`swift scripts/make-icon.swift Resources/AppIcon.iconset /tmp/preview.png` + `iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns`。设计：squircle 画布 + indigo→purple 对角渐变 + 左上玻璃高光 + 白色上升胶囊柱状 glyph（用量/成本motif），与卡片设计语言同系。
- **接入**：`package.sh` 拷 `AppIcon.icns` 进 bundle 并 `plutil -insert CFBundleIconFile -string AppIcon`。
- **Dock 占位图标坑**：bundle id 变更后 Dock 的运行中 app tile 仍显示通用占位（IconServices 缓存 + tile 图标来自运行进程）；修复 = `AppDelegate.applicationDidFinishLaunching` 里把 bundle 内 icns 赋给 `NSApp.applicationIconImage`（运行时兜底，绕过缓存）。已验证 Dock tile 显示新图标。

## 点卡片看详情（2026-12-24）

- **深链**：卡片根视图挂 `.widgetURL(URL(string: "ccusage-widget://detail"))`（卡内刷新按钮仍走自己的 App Intent，不冲突）；app 的 `CFBundleURLTypes` 注册 `ccusage-widget` scheme（generated Info.plist 没有对应 INFOPLIST_KEY，`package.sh` 构建后 `plutil -insert` + `lsregister -f`）。
- **路由**：状态窗口根视图 `.onOpenURL` 收 `ccusage-widget://…` → `openWindow(id: "detail")` 打开独立详情窗口（`Window` scene，单实例；重复点卡片只回焦不叠窗）。状态窗口另有「查看详情」按钮做 app 内入口。
- **详情窗口内容**：月/周/日三块磁贴 + 本月日均、Swift Charts 近 30 天费用柱状图（数据源 `daily30`，旧快照无该字段时回退 `daily7`）、按工具占比（金额 + 百分比 + accent 比例条）、逐日明细表；右上角复用 `UsageRefresher.runAndReloadWidget` 刷新并回灌卡片。

## 设计语言（2026-12-23 卡片重设计）

对齐 Apple macOS（Liquid Glass 世代）小组件语言，替换自拟的紫色渐变：

- **背景交给系统**：不再自绘 `containerBackground` 渐变；macOS 桌面卡片由系统 clear-glass 材质渲染、随壁纸与明暗自适应（Apple 文档：Mac 小组件为 accented/clear-glass 或 full-color 渲染）。
- **层次用 Apple 词汇**：内嵌面板 = 自适应半透明填充 + 0.5pt hairline 描边（continuous corner）；行间分隔 = `NSColor.separatorColor` hairline；按钮 = 圆形半透明底 + hairline 的无边框 symbol 控件。
- **排版层级**：hero 数字 = SF Pro Rounded bold + `.monospacedDigit()` + `.widgetAccentable()`；标签 `.caption` secondary；token 行 `.caption2` tertiary；medium 卡指标行改两行式（标签+右对齐金额 / 下一行 token）避免 345pt 宽度下截断；右栏固定 132pt。
- **数据可视化**：按工具列表加 Screen-Time 式比例条（hairline 轨道 + accent 填充，宽度 ∝ 占首名份额）。

## 国际化 / 白天夜间 / 卡内刷新（2026-12-23 增强）

- **i18n**：`Localization/zh-Hans.lproj/Localizable.strings` 与 `en.lproj` 为唯一文案源；widget 与状态 app 全部文案走 `localized("key")`；系统语言（本机 zh-Hans-CN）决定渲染语言，已实测中文标签生效。gallery 显示名/描述也用 `Text("widget.name")` 等键本地化。
- **白天/夜间背景**：`UsageCardBackground` 用动态 `NSColor`（`appearance.bestMatch(from: [.aqua, .darkAqua])`）做明暗两套渐变，经 `.containerBackground(for: .widget)` 挂到卡片；明暗切换时系统重渲染即换背景（已用明/暗双模式桌面截图验证：暗=深紫渐变、明=浅薰衣草渐变+深色文字）。
- **卡内手动刷新**：卡片右上角圆形 `arrow.clockwise` 按钮 = `Button(intent: RefreshUsageIntent())`（交互小组件需 macOS 14+，本机 26.x 满足；Apple 文档：widget 内按钮走 App Intents，`perform()` 在 app 进程执行、非沙箱，`openAppWhenRun=false` 不弹窗口）。intent 同步跑 `refresh-usage.sh`（120s 看门狗）后 `WidgetCenter.reloadTimelines` 两个 kind，卡片立即重读 usage.json。`refresh-usage.sh` 已改为沙箱自适应：在真实目录/容器镜像里选第一个可写目录落盘，再镜像到另一个（任何进程上下文运行都安全）。

## 附：从零添加一个 macOS 桌面小组件的通用清单

1. **数据层先行**：launchd job + CLI 产出 JSON（原子写）；沙箱 extension 的 `applicationSupportDirectory` 落在自己容器里 → 双写真实目录 + `~/Library/Containers/<ext-id>/Data/...` 镜像。
2. **工程**：xcodegen 三 target（共享库 + app + app-extension）；app target 要 `GENERATE_INFOPLIST_FILE: YES`；extension info plist 必须含 `NSExtension.NSExtensionPointIdentifier = com.apple.widgetkit-extension`（xcodegen 2.49 会吞掉自定义 plist 里的该 dict，构建后 `plutil -insert` 补回）。
3. **签名**：extension 必须带 `com.apple.security.app-sandbox` entitlement——pkd 硬性要求，缺了则 pluginkit/gallery 静默跳过（`log show | grep pkd` 看 "plug-ins must be sandboxed"）；ad-hoc 签名即可过枚举，无需证书身份。
4. **安装**：放 `/Applications` + `lsregister -f`。
5. **验证三层**：pkd 日志（枚举是否被拒）→ `pluginkit -mAvvv`（是否进名单）→ Edit Widgets gallery（是否可添加）。
6. **最后一步手势**：右键桌面 → Edit Widgets → 拖入桌面（与系统小组件同一操作）。

## 与 Raycast 的关系

无。Raycast 侧的 basalt-raycast 扩展（聊天 / Basalt metrics / ccusage 列表）原样保留，两者数据源独立（Raycast 扩展实时 shell 出 ccusage；本 widget 读 launchd 缓存文件）。

## 开源

本项目以 [MIT License](LICENSE) 开源，欢迎 Issue / PR。

- [贡献指南](CONTRIBUTING.md) · [安全政策](SECURITY.md) · [AI 协作政策](AI_POLICY.md)
- [变更日志](CHANGELOG.md) · [Agent 工程指令](AGENTS.md)
