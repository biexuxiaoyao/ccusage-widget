# 变更日志 (CHANGELOG.md)

> **作用**：记录项目的所有版本变更、功能新增、Bug 修复、破坏性变更。
> **面向对象**：人类开发者、产品、用户。

版本号遵循 [Semantic Versioning 2.0.0](https://semver.org/lang/zh-CN/)（MAJOR.MINOR.PATCH）。变更分类：✨ 新功能 · 🐛 修复 · 💥 破坏性变更 · 📝 文档 · 🔧 构建/工具。

## [1.2.1] - 2026-12-24

### 🐛 修复
- medium/small 卡片 stale 档溢出裁切：freshness 提示由卡片底部独立行改为**标题行内联**（刷新圆盘左侧单行小字，`lineLimit(1)` + 尾部截断）。此前 macOS medium 表面高度固定（≈173pt），stale 档底部 freshness 行使内容越限 ≈16pt，标题行/按工具标签/刷新圆盘顶部与 freshness 行底部均被裁切；内联化后卡片不再因新鲜度提示 overflow。新增短格式键 `freshness.stale.short`（zh "%d 分钟前" / en "%d min ago"，`%d` 为距 `generatedAt` 的整分钟数）；旧键 `freshness.stale` 保留（状态窗仍在消费）。expired 档警告同步并入标题行（单行、尾部截断），卡片语义文案与行组/面板/刷新圆盘布局尺寸不变

## [1.2.0] - 2026-12-24

### 🔧 构建/工具
- `install.sh` 的 launchd plist 模板 `StartInterval` 初值 600 → 36000（秒）：与 7b 起 settings.json `refreshIntervalMinutes` 默认 600 分钟对齐。此前重装会把周期重置回 600 秒（10 分钟），与用户配置（默认 600 分钟）不一致，doctor 报 WARN；现在初值即默认口径，app 侧用户改动仍由状态窗重写该键

### ✨ 新功能
- 明细窗统计范围选择（7/30/90 天）：头部新增分段选择控件，趋势图与逐日明细表只展示所选窗口 `[today-(N-1), today]`（本地日历日，缺行即缺数据点），默认 30 天（现状行为不变）。范围偏好走 `@AppStorage`（UserDefaults 视图偏好，不进 settings.json 数据契约，卡片 small/medium 语义与文案不动）。数据层配套：`refresh-usage.sh` 改 `ccusage daily --json --last 91`，`merge-usage.js --derive-from-daily30` 的 `daily30` 透传上限 31 → 91 条（字段名保留历史拼写），today/week/month/daily7/agents 派生口径不变（31 天月份月界覆盖仍保留）；`docs/data-contract.md` 同步 `daily30` 行数口径与消费方说明。中英双语 keys（`detail.range` / `detail.range.days`，`detail.trend` 改为 `%d` 插值）；`merge-usage.derive.test.js` 新增 91 天透传契约用例

### 🔧 构建/工具
- `scripts/make-dmg.sh` 产物口径对齐 GitHub Release：现同时产出 zip（`ditto -c -k --keepParent`，顶层 `CCUsageWidget.app/`，与历史 Release zip 结构一致）及 dmg/zip 两个 `.sha256`，sha256 均为裸文件名格式（`shasum -a 256 -c` 在 build/ 下直接可验）；此前仅产 dmg 且其 sha256 含 `build/` 路径前缀，Release 四资产需手工重生成（v1.1.0 遗留③）。dmg 布局与 UDZO 参数不变

## [1.1.0] - 2026-12-24

### ⚡ 性能
- 刷新脚本 CLI 调用数 6 → 2：`refresh-usage.sh` 改为单次 `ccusage daily --json --last 31` + `monthly --json --by-agent --last 1`，today/week/month/daily7/daily30 由 `merge-usage.js --derive-from-daily30` 从逐日行派生（周界=本地周一 00:00、月界=本地 1 日，与专用 weekly/monthly CLI 输出实测逐字段相等；month cost 存在 ≤1 ULP 浮点求和顺序差，显示精度下不可见）。单轮刷新 ~8s → ~3.4s，launchd 600s 周期下 CPU 占用约降 60%。`--last 31` 保证 31 天月份最后一天仍完整覆盖月界；`daily30` 字段最多 31 条（图表按实际长度渲染）。新增 `scripts/merge-usage.derive.test.js` 12 例（含跨月/跨年/月未/周一起始/降级边界）；遗留 6 输入模式与其 8 例测试不变

### ✨ 新功能
- 自定义刷新周期：状态窗新增"刷新周期（分钟）"输入（60–1440，默认 600）。改动后：`settings.json` 新增 `refreshIntervalMinutes` 字段双写持久化（坏值/越界回落默认，不夹边）；`RefreshJobPlist`（CCUsageCore 纯函数）幂等重写 `~/Library/LaunchAgents/com.xuyao.ccusage-widget.refresh.plist` 的 `StartInterval`（秒 = 分钟×60，仅改该键、其余键保留、唯一临时名+rename 原子写）；随后 `launchctl bootout && bootstrap && kickstart` 使新周期立即生效（宿主 app 非沙箱可直接驱动 launchctl）。bootout 失败容忍（job 可能未加载）、bootstrap 失败在状态窗橙色显示；`doctor.sh` 新增 settings.json 与 plist `StartInterval` 一致性比对（不一致 WARN 而非 FAIL——plist 可能被手改）。中英双语 keys（`settings.refresh-interval` / `settings.refresh-interval-hint` / `settings.interval.applied` / `settings.interval.failed` / `settings.save.failed`）；新增 `RefreshIntervalTests` 10 例（解码缺省/归一化/文件容错/往返/plist 重写幂等与错误分支）
- 隐私模式（金额打码）：状态窗新增"隐私模式"复选框，开启后卡片（small/medium）、状态窗与明细窗的所有金额显示为固定 "••••" 遮罩（`UsageFormat.maskedMoney`，不泄露位数），tokens 数字保留；设置持久化在同目录 `settings.json`（`SettingsStore`，宿主 app 双写真实目录+容器镜像，坏 JSON/缺失回落默认值），切换后 `WidgetReloader.reloadAll()` 促使卡片立即重载；中英双语 keys（`settings.privacy` / `privacy.masked`），新增 `PrivacyModeTests` 6 例
- 数据新鲜度分级显示（fresh / stale / expired）：以 usage.json 的 `generatedAt` 计算年龄（≤15min 无提示；15–60min 显示"数据来自 N 前"；>60min 或上次刷新报错显示过期警告），阈值常量收敛在 `UsageFormat.freshnessStaleAfter/freshnessExpiredAfter`；卡片（small/medium）与状态窗、明细窗均显示，中英双语 keys（`freshness.stale` / `freshness.expired` / `freshness.expired.error`）
- `refresh-usage.sh` 新增 `refresh-state.json` 旁车（原子写 + 镜像双写）：`lastAttemptAt` / `lastSuccessAt` / `lastError`；Swift 侧 `UsageStore.loadRefreshState()` 容错读取（缺失/坏 JSON → nil）
- 新鲜度单测 `UsageFreshnessTests`（注入 Date，覆盖阈值边界、lastError 覆盖、双 ISO 格式解析、部分字段解码）

### ♻️ 重构
- 刷新脚本执行与 timeline 重载收敛进 CCUsageCore：新增 `UsageRefreshRunner`（单一 spawn + 看门狗实现）、`WidgetReloader.reloadAll()`、`WidgetKind` 常量；Intent 与状态窗不再各写一份 Process/Pipe 代码
- `UsageStore.loadWithReason()` 单次读解码同时返回快照与失败原因；`UsageFormat.tokensWithUnit()` / `share()` 消除 7 处拼接与 2 份重复实现；`shortDate` 的 DateFormatter/Calendar 改为静态缓存
- 状态窗三行 Grid 与 medium 卡三行 metric 改为数据驱动循环；卡片头部行（品牌+刷新钮）抽为共享 `headerRow`

### 🐛 Bug 修复
- 卡片按 agent 占比条口径统一为总量占比：medium 卡 `agentRow` 分母由"首名成本"改为全体 agents 成本总和，与明细窗（DetailView）及 README"份额条"语义一致；改用总量后卡片条形视觉变短为预期结果（分母变大），布局尺寸不变；`ShareBar` 注释明确 `top` 参数 = 总量、份额钳制 0..1
- `UsageRefreshRunner.run` 看门狗默认 120s → 300s：refresh-usage.sh 等互斥锁最长 240s，旧看门狗会在脚本合法等锁时提前杀掉它（300s > 240s 锁超时 + 正常运行余量）
- `refresh-usage.sh` 并发与写入安全：新增 `mkdir` 非阻塞互斥锁（`.refresh.lock`，sleep 1 重试至多约 240s，超时 exit 1 并提示持有者 pid；锁内写持有者 pid，EXIT trap 清锁与残留临时文件）——修复 launchd / 状态窗刷新钮 / 卡内 intent 三路并发共用固定 `usage.json.tmp` 互相踩踏的问题；主写与镜像改用 `mktemp` 唯一临时名并在发布前校验非空；主 `mv` 失败显式报错非零退出，镜像失败降级为 ok 行附 `mirror=degraded`；ok 行只在主写入成功后打印，month 读取失败打 `month=?`
- `refresh-usage.sh` 陈旧锁回收 + work 目录泄漏修复：锁持有者被 SIGKILL（如刷新中途 app 被替换）时不走 EXIT trap，`.refresh.lock` 泄漏后每个 launchd 周期空等 240s 失败、且每周期泄漏一个空 `work.*` 目录（EXIT trap 装在锁循环之后，锁超时退出路径不清理）——现等待方检测到持有者 pid 已死即回收锁（无 pid 文件的锁等待 60s 后回收），EXIT trap 安装移到锁循环之前
- 状态窗 agent 行单位文案改用本地化键 `unit.tok`（原硬编码 `" tok"`，违反全文案走 localized() 的约定）
- `merge-usage.js` 数据契约硬化：周期行不再盲取 `rows[0]`——today 校验本地日期、week/month 校验周期格式，不符或空输入降级为零值快照并标记 `degraded: true`（不再整体抛错让卡片停留在旧数据）；新增 `scripts/merge-usage.test.js` 契约测试（8 例，`node --test`）

### 🔧 构建/工具
- GitHub Issue/PR 模板规范化：新增 `.github/ISSUE_TEMPLATE/bug_report.yml`（表单式 bug 报告：macOS 版本 / CPU 架构 / Xcode / node / ccusage 版本 + `./scripts/doctor.sh` 输出摘要引导）、`feature_request.yml`（动机 / 方案设想 / 影响 surface 多选）、`config.yml`（`blank_issues_enabled: true`，保留空白 issue 低门槛入口，理由见文件内注释）；原 `bug.yml` / `feature.yml` 被新模板取代删除。`pull_request_template.md` 重写为中英双语（中文为主，与 README.md 默认语言一致）并补齐勾选清单：doctor/build/test 三层验证、CHANGELOG、双语 strings 键一致、治理文件变更说明、docs/data-contract.md 同步。AGENTS.md 目录导航登记模板入口
- 新增单元测试 target `Tests/CCUsageCoreTests`（格式化阈值、share 钳制、JSON 解码 daily30 回退、zh/en 文案键对齐）
- 新增 GitHub Actions CI（.github/workflows/ci.yml）：push/PR 在 macos-15 上 xcodegen + xcodebuild test
- 拆分单体 `package.sh` 为职责单一脚本：`build.sh`（纯构建）、`test.sh`（xcodebuild test + `node --test scripts/*.test.js`）、`install.sh`（补 plist/资源/签名/装 /Applications/launchd）、`uninstall.sh`（逆操作，支持 `--dry-run`）、`doctor.sh`（只读环境诊断，逐项 OK/WARN/FAIL）；`package.sh` 保留为组合入口（= build + install），原有调用方式行为不变；新增 `env.sh` 共享环境探测（nvm/fnm/volta/mise/bun/npm-global 的 node 与 ccusage），`refresh-usage.sh` 改用它取 PATH 增量，探测不到时回落原硬编码 PATH（向后兼容），env.sh 随 app bundle 一同分发
- CI 门禁补强（.github/workflows/ci.yml）：原「node 契约测试 + xcodebuild test」两步合并为单一 `./scripts/test.sh` 步骤（内容等价且已本地验证）；新增 shellcheck 步骤（bash dialect，`-S warning`，目标零 error；zsh-only 的 `env.sh` 排除）；新增打包结构校验步骤（build.sh 产物中 app/appex 存在、对 install.sh 的 NSExtension plist 修补逻辑做 dry 验证、widget extension entitlements 含 `com.apple.security.app-sandbox`）；新增 doctor 只读诊断步骤（informational，不 gate 构建）；workflow 顶层收紧 `permissions: contents: read`
- 新增 `scripts/make-dmg.sh`：将 Release 产物打包为拖拽安装 DMG——`build/CCUsageWidget-<版本>-macOS.dmg`（UDZO，内含 /Applications 符号链接）+ 同名 `.sha256`（`shasum -a 256`，与 Release zip 资产同口径），命名对齐现有 `CCUsageWidget-1.0.1-macOS.zip`；版本号读自 app Info.plist 的 `CFBundleShortVersionString`（缺失即报错），`project.yml` 相应为宿主 app 补 `MARKETING_VERSION: "1.0.1"`（GENERATE_INFOPLIST_FILE 此前不产出该键；发版 bump tag 时需同步改这里）；不重签名（沿用 install.sh 的 ad-hoc 产物）；独立脚本，`package.sh` 的 build+install 组合语义不变

### 📝 文档
- AI_POLICY.md 补入盲审（2026-12 外部评审）四条规则：真实数据不入测试样本/fixture/文档示例（§4 边界）、大重构 PR/交接须说明回滚方案（§3 验收规则）、CI/签名/entitlements 变更重点审查（§3 验收规则）、新增 Agent 指令/配置默认待维护者审查（§4 边界）
- README / README.en.md「安装」节新增 Homebrew 安装方式（`brew install --cask biexuxiaoyao/tap/ccusage-widget`，Homebrew tap 分发通道），源码路径标注为贡献者路径
- README / README.en.md Homebrew 节补两条用户须知：① Release zip 为 ad-hoc 签名未公证，首开被拦时右键 → 打开一次（DMG / 源码路径同理）；② cask 与 `scripts/install.sh` 共用同一 app 路径与同一 launchd 任务（`com.xuyao.ccusage-widget.refresh`），两通道互相覆盖、建议选定其一，`install.sh` 重装会将自定义刷新周期重置回 600s 默认值。tap 仓库（biexuxiaoyao/homebrew-tap）cask 同步补维护方式注释头（每次新 release 更新 version/sha256/url 三处 + fetch/audit/info 门禁）与未公证说明（d529cab 已推送）
- README「构建与安装」重写为分场景流程：贡献者验证三件套（`doctor.sh` → `build.sh` → `test.sh`，不改系统）与安装（`build.sh` + `install.sh`）分离，`package.sh` 标注为组合入口，补 `uninstall.sh` 说明
- README 新增「成本统计口径」节：金额 = ccusage 按 API 等价价估算的参考成本，≠ 订阅账单实付、≠ 订阅额度余额；周期按本机时区；unpriced 模型成本按 0；数据全本地
- README 新增「致谢 / Acknowledgements」节（上游 ccusage + 本项目附加价值）；README 头部与 README.en.md 互加中英切换链接
- 新增 README.en.md（英文 README，与中文版逐节对齐）
- 新增 docs/data-contract.md：usage.json / refresh-state.json 逐字段契约（类型/可空性/生成方/消费方、degraded 语义、新鲜度阈值 900s/3600s、边界场景行为表），全部与 Usage.swift / merge-usage.js / refresh-usage.sh 实际代码核对
- 新增 docs/troubleshooting.md：可公开排障（gallery 不显示三层排查链、数据不更新、语言切换需 timeline 重建、Material 覆盖、构建测试失败）
- AGENTS.md 目录导航补 `docs/` 两条目（治理文件变更原因：新文档需登记才可被 Agent 发现）
- README 重排为开源标准结构：简介 / 特性 / 要求 / 构建与安装 / 架构 / 数据与隐私 / 已知坑（17 条压缩为 8 条高价值项）/ 通用清单 / 贡献 / 开源；移除私人环境内容（Raycast 关联段落、npm 全局路径、逐日开发记录、agent 调试笔记）；开发记录类内容已在此前 1.0.0 条目中归档
- README 头图（assets/readme-card.png）替换为 mock 数据版中文卡片（月 $1,400.50 / 周 $312.50 / 今日 $42.18，工具 Claude / Cursor / Codex），不再含真实用量；token 单位显示为完整词 "tokens"
- `unit.tok` 文案 "tok" → "tokens"：缩写易被误读为渲染截断，中英统一为完整词
- README 移除「已知坑」「通用清单」两节（开发手记性质，移至仓库外层维护者手记）；「要求」补充 ccusage 前置依赖与安装命令；文末新增 Star History 图

## [1.0.0] - 2026-12-24

> 首个开源版本。

### ✨ 新增功能
- WidgetKit 桌面 / 通知中心小组件两种尺寸：small 卡（月成本大字 + 今日）、medium 卡（月/周/日汇总 + 按工具份额条）
- 明细窗口：月/周/日磁贴、本月日均、近 30 天费用柱状图（Swift Charts）、按工具占比、逐日明细表
- launchd 每 600s 定时刷新：`ccusage` CLI → `merge-usage.js` 聚合 → 原子写 `usage.json`（真实目录 + 沙箱容器镜像双写）
- 卡内手动刷新按钮（App Intents + `WidgetCenter.reloadTimelines`，交互需 macOS 14+）
- 点卡片深链 `ccusage-widget://detail` 直达明细窗口
- 中 / 英双语本地化（zh-Hans、en，随系统语言渲染）
- 应用图标 + Dock 占位图标运行时兜底

### 📝 文档
- README：架构图、构建与安装、已知坑清单（17 条实测结论）、从零添加桌面小组件通用清单
- CONTRIBUTING / SECURITY / AI_POLICY / AGENTS.md / CHANGELOG（本次开源治理文档集）

## 历史版本

| 版本 | 发布日期 | 说明 |
|------|---------|------|
| 1.0.0 | 2026-12-24 | 首个开源版本 |

---

**维护提示**：发布版本时将 [未发布] 内容移动到新版本号下，并同步上表。
