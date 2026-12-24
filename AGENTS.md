# AGENTS.md — CCUsageWidget

> macOS 桌面 ccusage 用量小组件（WidgetKit）。本文件面向在本仓库工作的 AI Agent；人类入门请读 [README.md](README.md)。

## 项目事实

- 技术栈：Swift（SwiftUI + WidgetKit + Swift Charts）、zsh/node 脚本、xcodegen 生成 Xcode 工程
- 仓库性质：macOS 桌面小组件 app（宿主 app + widget extension + 共享库三 target）
- 默认分支：`main`

## 常用命令

```bash
./scripts/doctor.sh        # 环境诊断（只读）：工具链/node/ccusage/launchd/数据文件，逐项 OK/WARN/FAIL
./scripts/build.sh         # 纯构建：xcodegen generate + xcodebuild → build/（日志 /tmp/ccusage-widget-build.log）
./scripts/test.sh          # 自动化测试：xcodebuild test（Tests/CCUsageCoreTests）+ node --test scripts/*.test.js
./scripts/package.sh       # 组合入口 = build.sh + install.sh（构建+签名+装 /Applications+launchd；门禁命令，向后兼容）
./scripts/install.sh       # 构建后打包安装：补 plist/资源/图标 → ad-hoc 签名 → /Applications → lsregister → launchd（需先 build.sh）
./scripts/uninstall.sh     # 逆操作：launchctl bootout + 删 plist + 删 /Applications/CCUsageWidget.app（支持 --dry-run）
```

单元测试 target = `Tests/CCUsageCoreTests`（格式化阈值、JSON 解码回退、双语 key 对齐）+ node 契约测试 `scripts/*.test.js`（merge-usage.js）；无 lint CI。GitHub Actions 对 push/PR 跑构建+单测（.github/workflows/ci.yml）。验证 = 构建 0 error + 单测通过 + 手动验证（见下「修改与验证」）。

## 目录导航

- `project.yml` — xcodegen 工程定义（唯一真源；改 target/配置改这里，不改 .xcodeproj）
- `Sources/CCUsageCore/` — 共享库：usage.json 数据模型、RefreshUsageIntent
- `Sources/CCUsageWidgetApp/` — 宿主 app：状态窗口、明细窗口（Swift Charts）
- `Sources/CCUsageWidgetExtension/` — widget extension：small / medium 卡片视图
- `scripts/` — `build.sh` / `test.sh` / `install.sh` / `uninstall.sh` / `doctor.sh`（构建测试安装卸载诊断）、`package.sh`（组合入口）、`env.sh`（node/ccusage 环境探测，供 source）、`refresh-usage.sh` + `merge-usage.js`（数据刷新）、`make-icon.swift`
- `Localization/{zh-Hans,en}.lproj/` — 全部 UI 文案的唯一来源
- `Config/` — extension entitlements 与 info plist
- `docs/data-contract.md` — usage.json / refresh-state.json 字段契约（改数据层字段前必读，改后同步）
- `docs/troubleshooting.md` — 可公开排障指南（gallery 不显示 / 数据不更新 / 语言切换 / Material）
- `.github/ISSUE_TEMPLATE/` — GitHub Issue 表单模板（bug_report / feature_request / config）与 `.github/pull_request_template.md` PR 模板（治理文件，按禁止事项第 1 条在此登记；模板非指令文件，仅登记入口）
- 深入文档：已知坑与 widget 通用清单已移出仓库，存于维护者本地手记（仓库同级 `../macos-widget-dev-notes.md`，外部贡献者环境中可能不存在）；改动前必读，新坑追加到该手记

## 关键约定（违反会出错）

- 宿主 app bundle id 必须是 extension bundle id 的前缀（`com.xuyao.ccusage-widget` ⊂ `…widget.widget` 式前缀规则由 xcodebuild 强制）。
- xcodegen 会吞掉自定义 info plist 的 `NSExtension` dict：`install.sh` 构建后 `plutil -insert` 补回，勿删该步骤。
- `Config/WidgetExtensionInfo.plist` 是 xcodegen 的**输出**而非输入（每次 generate 按内置默认值重写，手改即被还原）；覆盖 extension Info.plist 键的唯一持久通道 = project.yml 的 `info.properties`（构建期 `$(MARKETING_VERSION)` 等展开）。v1.2.0 实测。
- 全部 UI 文案走 `localized("key")`（Core 内 NSLocalizedString 封装），禁止裸 `String(localized:)` 与新硬编码字符串。
- 数据文件双写：launchd 写真实目录 + 沙箱容器镜像；widget 读容器副本。改数据路径必须两边同步。
- widget 表面内嵌面板禁用 Material（会盖在内容上）：用 `Color.primary.opacity(...)` + hairline 描边。
- 强制重载 timeline 前先 `pkill -f CCUsageWidgetExtension`（暖进程持有旧二进制镜像）。

## 修改与验证

1. 改动前：读维护者手记（`../macos-widget-dev-notes.md`，若存在）与目标模块源码。
2. 改动后：`./scripts/package.sh` 构建（`grep -c "error:" /tmp/ccusage-widget-build.log` 应为 0）+ 单测通过，再手动验证受影响 surface：桌面卡片渲染、明细窗口、（涉及数据层时）`log show --predicate 'subsystem == "com.xuyao.ccusage-widget.widget"'` 看 timeline 投递。
3. 无法验证时：明确标注“未验证”及原因，不声称通过。
4. 范围控制：任务授权之外的问题先报告，不顺手修改。
5. 新踩的坑写入维护者手记（`../macos-widget-dev-notes.md`），行为变化同步 CHANGELOG。

## 禁止事项

- 不在本文件之外新增指令文件而不在此登记。
- 不把私人环境信息（本机绝对路径、凭证引用、个人记忆配置）写入本仓库公开文件。
- 不修改治理文件（.github/、AGENTS.md、LICENSE）而不说明原因。
- 相关文档：[CONTRIBUTING.md](CONTRIBUTING.md) · [AI_POLICY.md](AI_POLICY.md) · [SECURITY.md](SECURITY.md) · [CHANGELOG.md](CHANGELOG.md)
