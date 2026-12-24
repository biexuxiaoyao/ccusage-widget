# 排障指南（Troubleshooting）

> 面向在本机安装 / 二次开发本项目的用户与贡献者。所有命令均可在干净仓库环境复现；先跑 `./scripts/doctor.sh`（只读诊断，逐项给出修复建议）。

## 1. Edit Widgets 里搜不到 / 卡片添加后不显示

按三层排查链逐层确认（每层通过再看下一层）：

1. **pkd 是否枚举了 extension**：

   ```sh
   log show --last 5m | grep -i pkd
   ```

   若出现 "plug-ins must be sandboxed" 一类拒绝：widget extension 缺少 `com.apple.security.app-sandbox` entitlement（pkd 硬性要求，缺了会被静默跳过）。检查 `Config/` 下的 entitlements 是否含该键、构建产物 appex 是否带上。ad-hoc 签名即可过枚举，不需要开发者证书。

2. **pluginkit 名单**：

   ```sh
   pluginkit -mAvvv | grep -i ccusage
   ```

   不在名单里：确认宿主 app 装在 `/Applications`（WidgetKit gallery 会跳过其他目录下宿主 app 的 widget extension），并执行 `lsregister -f /Applications/CCUsageWidget.app` 后重开 Edit Widgets。

3. **NSExtension dict 是否被 xcodegen 吞掉**：xcodegen 生成工程时会丢失自定义 info plist 里的 `NSExtension` dict，gallery 因此不认 extension。`install.sh` 已用 `plutil -insert` 补回（勿删该步骤）；手工构建流程需自行补：

   ```sh
   plutil -insert NSExtension -xml '<dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>' \
     /Applications/CCUsageWidget.app/Contents/PlugIns/CCUsageWidgetExtension.appex/Contents/Info.plist
   ```

另外：宿主 app bundle id 必须是 extension bundle id 的前缀（xcodebuild 强制），改 host id 比改 extension id 安全——已放置的桌面卡片跟 extension id 走。

## 2. 数据不更新 / 卡片显示旧数据

```sh
./scripts/doctor.sh                                          # 先看逐项诊断
launchctl print gui/$UID/com.xuyao.ccusage-widget.refresh    # launchd 任务是否加载、上次退出码
tail -20 ~/Library/Logs/ccusage-widget-refresh.err.log       # 刷新失败原因
cat "$HOME/Library/Application Support/CCUsageWidget/refresh-state.json"   # lastError / lastSuccessAt
```

常见原因：

- **ccusage 不在 PATH**（nvm/fnm/volta/mise/bun 装的 node 尤其常见）：`scripts/env.sh` 会自动探测常见 node manager 的 bin 目录；仍找不到时用 `CCUSAGE_BIN` 显式指定可执行文件路径。
- **launchd 任务未注册**：重跑 `./scripts/install.sh`（可重入）。
- **刷新互斥锁卡住**：launchd / 状态窗 / 卡内按钮三路共用 `.refresh.lock`，等锁最长约 240s 后报错退出（错误信息含持有者 pid）；日志里看到锁超时报错时确认没有挂死的刷新进程。
- **镜像双写降级**：主目录写成功但沙箱容器镜像失败时，ok 行会带 `mirror=degraded`——此时卡片（读容器副本）看到的可能是旧数据。确认容器路径可写，或重跑一次刷新。
- **数据文件字段契约**（哪些情况降级为零值、`degraded` 何含义）见 [data-contract.md](data-contract.md)。

## 3. 改了系统语言但卡片文案不变

Timeline 是缓存渲染的：语言切换本身不触发 `getTimeline` 重跑。可靠的重建方式（按可靠性排序）：

1. **app 内刷新动作**：状态窗 Refresh 按钮 / 卡内刷新按钮会走 `WidgetCenter.reloadTimelines`（必须由带 appex 依赖的进程发出，CLI 裸调会报 `ChronoCoreErrorDomain Code=27`）。
2. **先杀暖进程再触发**：暖进程持有旧二进制镜像，timeline 重载会复用旧视图：

   ```sh
   pkill -f CCUsageWidgetExtension
   ```

   注意 `open -a` 宿主 app 不保证触发 timeline 重建（宿主存活时只是激活）。
3. **等系统策略重载**：timeline 以 `.after(+300s)` 策略请求刷新，系统可能推迟，最迟一个策略周期内会跟上。

语言切换实验（验证双语渲染）：

```sh
defaults write -g AppleLanguages -array en   # 或 -array zh-Hans
pkill -f CCUsageWidgetExtension
open -a /Applications/CCUsageWidget.app
# 观察卡片后恢复：defaults write -g AppleLanguages -array zh-Hans
```

## 4. 卡片内嵌面板看起来"发灰 / 盖住内容"

macOS widget 表面（尤其系统玻璃材质上）会在内容之上再合成一层 Material，导致内嵌面板颜色异常。约定：**widget 表面内嵌面板禁用 Material**，改用显式语义透明度 + 发丝描边：

```swift
.background(Color.primary.opacity(0.06))
.overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
```

明暗自适应由语义色（`.primary` / `.secondary` / 系统 accent）保证，不要硬编码颜色。

## 5. 构建 / 测试失败

```sh
grep -c "error:" /tmp/ccusage-widget-build.log   # 应为 0；>0 时看日志尾部
grep -n "error" /tmp/ccusage-widget-test.log     # 单测/契约测试失败详情
```

- xcodebuild 报 bundle id 前缀校验错误 → 见上文「宿主 app bundle id 必须是 extension bundle id 的前缀」。
- node 契约测试失败 → 多为 `merge-usage.js` 输出结构变化，对照 [data-contract.md](data-contract.md) 与 `scripts/merge-usage.test.js`。
- CI 与本地等价：GitHub Actions 对 push/PR 跑 `./scripts/test.sh` 同等门禁（`.github/workflows/ci.yml`）。
## 6. 明细窗 90 天窗口行数不足 90

正常现象。`daily30` 字段上限 91 行，但实际行数 = 本机 ccusage 历史（它扫描本地 JSONL 记录，起点是你第一条用量记录，不是固定 90 天前）。范围选择器只渲染存在的行；历史不足时 90 天档与 30 天档行数相同。用 `~/Library/Application Support/CCUsageWidget/usage.json` 的 `daily30` 数组长度可自证。

## 7. `brew uninstall --cask` 之后刷新任务消失

cask 的 uninstall stanza 会连带删除共享的 `~/Library/LaunchAgents/com.xuyao.ccusage-widget.refresh.plist`（`/Applications` 的 app 副本不受影响）。重跑 `./scripts/install.sh` 即恢复刷新任务与周期初值（默认 600 分钟）；`./scripts/doctor.sh` 可验证（`[OK] launchd job … loaded`）。
