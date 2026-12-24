# 数据契约（Data Contract）

> 本文档描述 widget 数据层 JSON 文件的字段契约。所有行为均与仓库代码核对：
> - 写入方：`scripts/refresh-usage.sh`（launchd 定时任务 / 状态窗 Refresh / 卡内刷新 intent 共用）；`Sources/CCUsageCore/SettingsStore.swift`（settings.json，宿主 app 写入）
> - 聚合方：`scripts/merge-usage.js`（stdout 输出 usage.json 内容）
> - 读取方：`Sources/CCUsageCore/Usage.swift`（`UsageSummary` / `RefreshState` / `UsageStore`）、`Sources/CCUsageCore/SettingsStore.swift`（`AppSettings`）

## 文件位置

两个文件都写在同一目录，且由 `refresh-usage.sh` **双写**（真实目录 + 沙箱容器镜像，取第一个可写目录为主、另一个可写目录为镜像）：

| 进程 | 路径 |
|------|------|
| launchd job / 宿主 app / 刷新 intent（非沙箱） | `~/Library/Application Support/CCUsageWidget/` |
| widget extension（沙箱） | `~/Library/Containers/com.xuyao.ccusage-widget.widget/Data/Library/Application Support/CCUsageWidget/` |

`UsageStore` 用 `applicationSupportDirectory` 解析路径，因此每个进程自动读到自己可见的那份副本。写入为原子发布（`mktemp` 唯一临时名 + `mv`），发布前校验非空。

## usage.json

由 `merge-usage.js` 生成，Swift 侧模型为 `UsageSummary`（`Codable`）。`merge-usage.js` 有两种输入模式，输出契约相同：

- **派生模式（当前 `refresh-usage.sh` 使用，phase 4b）**：`node merge-usage.js --derive-from-daily30 <daily-range> <monthly-by-agent> [--now YYYY-MM-DD]`（flag 名保留历史拼写，逐日行上限已扩至 91 天）。只消费 2 个 `ccusage` 导出：`daily --json --last 91`（逐日行）与 `monthly --json --by-agent --last 1`。`today` / `week` / `month` / `daily7` / `daily30` 全部由逐日行派生：周界 = 本地周一 00:00（与 `ccusage weekly` 的 period 口径一致，已实测逐字段相等），月界 = 本地 1 日；`daily7` = `[today-6, today]` 过滤；`agents` 仍来自 `--by-agent` 导出。`--now` 为测试钩子（钉住"今天"，用于跨月/跨年边界用例）。
- **遗留 6 输入模式（保留，`merge-usage.test.js` 覆盖）**：`merge-usage.js <daily-last1> <weekly> <monthly> <monthly-by-agent> <daily-last7> [daily-last30]`，聚合 6 个 `ccusage` JSON 导出。

派生模式的降级语义与遗留模式逐节对齐：daily-range 不可读 → 全部 section 零值 + `degraded: true`；某 section 在逐日行中无匹配行（如今日无使用）→ 零值行（period 回落规则同遗留模式：today 回落本地今日、week/month 回落空字符串）+ `degraded: true`。实测等价性：并行导出下 today/week/daily7/daily30/agents 与遗留 6 输入模式逐字段相同；month 的 cost 存在 ≤1 ULP 的浮点求和顺序差（~5.7e-14，`toFixed(2)` 显示精度下不可见），tokens 精确相等。覆盖边界：`--last 91` 保证明细窗 90 天范围档完整覆盖，同时保留 31 天月份在其最后一天仍完整覆盖 1 日（原 `--last 31` 的月界语义）。

| 字段 | 类型 | 可空 | 生成方 | 消费方 | 说明 |
|------|------|------|--------|--------|------|
| `generatedAt` | string（ISO-8601 UTC，`new Date().toISOString()`，含毫秒与 `Z`） | 否 | merge-usage.js | `UsageFormat.freshness` / `relativeAge`（新鲜度分级） | 每次刷新都重写；不可解析时新鲜度按 `.expired` 处理 |
| `today` | object（UsagePeriod） | 否 | merge-usage.js（校验 `period === 本地今日`） | small/medium 卡、明细窗磁贴 | 上游缺失或 period 不符 → 零值行（`cost: 0, tokens: 0`，period 回落为本地今日）并置 `degraded` |
| `today.period` | string（`YYYY-MM-DD`，本地日历日） | 否 | 同上 | 状态窗显示 | |
| `today.cost` | number（USD，Double） | 否 | 上游 `totalCost`，非有限数按 0 | 卡片金额 | |
| `today.tokens` | integer（Int64，四舍五入） | 否 | 上游 `totalTokens`，非有限数按 0 | 卡片 token 数 | |
| `week` | object（UsagePeriod） | 否 | merge-usage.js（period 须为合法日历日期 `YYYY-MM-DD`，否则零值行 + `degraded`） | medium 卡、明细窗 | 零值回落时 `period` 为空字符串 |
| `month` | object（UsagePeriod） | 否 | merge-usage.js（period 须匹配 `YYYY-MM`，否则零值行 + `degraded`） | small/medium 卡、明细窗 | 同上 |
| `agents` | array of object（AgentUsage） | 否（可为空数组） | merge-usage.js（`ccusage monthly --by-agent`） | medium 卡份额条、明细窗占比 | 按 `cost` 降序；`name` 缺失回落 `"unknown"`；`totalCost/totalTokens` 缺失时用 `modelBreakdowns` 求和兜底 |
| `agents[].name` | string | 否 | 上游 `agent` 字段 | UI 显示 | |
| `agents[].cost` | number | 否 | 上游合计或 modelBreakdowns 求和 | 份额条分子 | |
| `agents[].tokens` | integer | 否 | 同上（input+output+cacheRead+cacheCreation） | UI 显示 | |
| `daily7` | array of object（DailyUsage） | 否（可为空数组） | merge-usage.js（`ccusage daily --last 7`） | medium 卡 7 日迷你趋势 | 按 `date` 升序 |
| `daily7[].date` | string（`YYYY-MM-DD`） | 否 | 上游 `period`，缺失为空字符串 | 图表/表排序键 | |
| `daily7[].cost` / `daily7[].tokens` | number / integer | 否 | 同 today 规则 | 图表 | |
| `daily30` | array of DailyUsage | **是**（可缺省） | merge-usage.js（派生模式：`daily --last 91` 可读时写入，**最多 91 条**；遗留模式：仅当 `--last 30` 导出文件存在时写入） | 明细窗趋势图与逐日表，按明细窗范围选择（7/30/90 天，`@AppStorage` 视图偏好，不进本契约）过滤后渲染（缺省时回退 `daily7`） | Swift 侧为 `Optional`，缺省时旧快照仍可解码；字段名保留历史拼写。派生模式多出的第 31+ 条用于覆盖明细窗 90 天档并保留 31 天月份月界覆盖；图表/表按过滤后数组实际长度渲染 |
| `degraded` | boolean | **是**（仅降级时写入 `true`） | merge-usage.js（任一输入缺失/不可解析/period 不符时） | 目前**无 Swift 消费方**：`UsageSummary` 未声明该字段，`Codable` 忽略多余键（契约注释即此意图：加键不破坏旧解码） | 语义 = "快照存在但部分内容是降级零值，非全量真实数据" |

`UsageSummary` 解码失败（如手改坏文件）时 `UsageStore.loadWithReason()` 返回 `(nil, reason)`：卡片渲染 "no data" 占位（localized key `no.data`），状态窗显示失败原因。

## refresh-state.json

由 `refresh-usage.sh` 直接写出（不经 merge-usage.js），Swift 侧模型为 `RefreshState`。所有字段均可空；文件缺失/不可读/坏 JSON → `loadRefreshState()` 返回 `nil`（不报错，新鲜度显示回退到 `generatedAt`）。

| 字段 | 类型 | 可空 | 写入时机 | 消费方 |
|------|------|------|----------|--------|
| `lastAttemptAt` | string（ISO-8601 UTC，`date -u +%FT%TZ`，无毫秒） | 是 | 取到互斥锁后立即写"本次尝试=now"（保留旧 success/error） | 无 UI 直接消费（诊断/排障用；`loadRefreshState()` 会解出但当前界面不显示） |
| `lastSuccessAt` | string（同格式） | 是 | 仅主写成功后写 now；失败保留旧值；成功时同时清空 `lastError` | 无 UI 直接消费（诊断用） |
| `lastError` | string（失败原因，截断至 200 字符） | 是 | 锁内任一 `fail` 路径写入；成功后置 `null` | `UsageFormat.freshness`：**非空 `lastError` 无条件判 `.expired`**（`FreshnessNotice` 显示 `freshness.expired.error`） |

## settings.json

用户设置（隐私模式开关 + 刷新周期），由**宿主 app 独占写入**（状态窗 Toggle / 间隔输入改动时原子写）：主写本进程可见目录（真实目录），再尽力镜像沙箱容器副本——镜像失败仅记 os_log/stderr，不阻断改动。刻意不用 UserDefaults：宿主 app 非沙箱而 extension 沙箱，二者的 UserDefaults 域互相隔离，JSON 文件与 usage.json 同目录双写才能让两边看到同一份设置。读取方（extension 与状态窗/明细窗）容错：文件缺失 / 不可读 / 坏 JSON → 默认值（privacyMode=false、refreshIntervalMinutes=600），不抛错。

| 字段 | 类型 | 可空 | 写入方 | 消费方 | 说明 |
|------|------|------|--------|--------|------|
| `privacyMode` | boolean | **是**（缺省按 `false` 解码） | 宿主 app `SettingsStore.save(privacyMode:)`（状态窗 Toggle） | `UsageTimelineProvider.entry()`（getTimeline 快照进 `UsageEntry.privacyMode`）、状态窗/明细窗 `UsageSession.reload()` | `true` → 所有金额位置渲染 `UsageFormat.maskedMoney`（固定 `••••`，localized `privacy.masked`，不泄露位数）；tokens 不打码。切换后宿主 app 调 `WidgetReloader.reloadAll()`，卡片在下次 timeline 重载时生效 |
| `refreshIntervalMinutes` | integer（分钟） | **是**（缺省 / 非数字 / 越界均按 `600` 解码；越界回落默认而非夹到边界，见 `AppSettings.normalizedInterval`） | 宿主 app `SettingsStore.save(privacyMode:refreshIntervalMinutes:)`（状态窗间隔输入） | `UsageSession.setRefreshInterval()` → `RefreshJobPlist.write(startInterval:)` 重写 launchd job plist 的 `StartInterval`（秒 = 分钟 × 60；仅改该键、其余键保留、原子写）并 `launchctl bootout && bootstrap && kickstart`；`doctor.sh` 比对两者一致性（不一致 WARN 不 FAIL，plist 可能被手改） | 合法域 60–1440 分钟，默认 600。plist 初始由 `scripts/install.sh` 写入（`StartInterval` 600）；本字段是刷新周期真源，plist 的 `StartInterval` 只是其投影 |

## 新鲜度阈值（唯一真源：`UsageFormat`）

| 常量 | 值 | 语义 |
|------|----|------|
| `freshnessStaleAfter` | 900 s（15 min） | `generatedAt` 年龄 ≤ 900 s → `.fresh`（无提示） |
| `freshnessExpiredAfter` | 3600 s（60 min） | 900 s < 年龄 ≤ 3600 s → `.stale`（"数据来自 N 前"）；> 3600 s → `.expired` |

覆盖规则（优先于年龄）：`lastError` 非空 → `.expired`；`generatedAt` 缺失或不可解析 → `.expired`（新鲜度未知）。`generatedAt` 解析兼容两种脚本格式（带/不带毫秒的 ISO-8601）。

## 边界场景行为表

| 场景 | merge-usage.js 行为 | Swift / UI 行为 |
|------|--------------------|-----------------|
| 今天无使用（上游返回今日零值行） | 正常行，`cost: 0, tokens: 0`，**不置** `degraded` | 卡片显示 0 |
| 上游 JSON 为空数组 / 缺 key / 不可解析 | 对应 section 降级为零值行（period 回落），置 `degraded: true`，stderr 记 warn；整体仍产出快照 | 卡片显示零值；数据仍可读 |
| period 字段缺失或格式不符（today 非本地日 / week 非日历日 / month 非 `YYYY-MM`） | 同上：零值行 + `degraded: true` | 同上 |
| `agents` 上游缺 `totalCost/totalTokens` | 用 `modelBreakdowns` 求和兜底；仍缺则 0 | 正常渲染 |
| `daily30` 导出文件不存在 | 不写 `daily30` 键 | Swift 解码为 `nil`，明细窗回退用 `daily7`（`daily30 ?? daily7 ?? []`，旧快照兼容） |
| usage.json 文件缺失 | —（launchd 尚未跑过） | 卡片 "no data" 占位；状态窗提示 launchd 未运行 |
| usage.json 解码失败（坏 JSON / 类型不符） | — | `loadWithReason()` 返回失败原因；卡片 "no data"；状态窗显示解码错误 |
| refresh-state.json 缺失/坏 | — | `loadRefreshState()` 返回 `nil`；新鲜度回退用 `generatedAt` |
| 上次刷新失败（`lastError` 非空） | — | 无论快照年龄，新鲜度判 `.expired` 并显示错误 |

## 修改契约时的同步义务

- 改字段必须同时改：`merge-usage.js`（及 `merge-usage.test.js`）、`Usage.swift` 模型、本文档。
- 新字段用"Optional / 忽略未知键"模式加入，保证旧快照可解码（`daily30`、`degraded` 即先例）。
