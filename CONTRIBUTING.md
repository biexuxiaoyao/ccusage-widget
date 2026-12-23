# 贡献指南（CONTRIBUTING）

> 作用：贡献流程入口。面向对象：想给 CCUsageWidget 提 Issue / PR 的人与 Agent。

感谢关注 CCUsageWidget。流程刻意保持轻量——以下每条都是本仓库实际执行的环节。

## 报告问题（Issue）

- 提交前搜索已有 issue。
- Bug：使用 Bug 报告模板，附环境信息（macOS 版本、ccusage 版本、Node 版本）与复现步骤。
- 功能建议：使用功能建议模板，说明背景与期望。
- 维护者响应无固定时限承诺；重要 issue 会被标记与讨论。

## 提交贡献（PR）

1. Fork 本仓库，从 `main` 创建功能分支：`feat/xxx`、`fix/xxx`。
2. 一个 PR 聚焦一件事；大改动或破坏性变更先开 issue 讨论。
3. 本地开发：

   ```bash
   brew install xcodegen        # 工程生成器
   git clone https://github.com/biexuxiaoyao/ccusage-widget.git
   cd ccusage-widget
   ./scripts/doctor.sh          # 环境诊断（只读）：工具链 / node / ccusage / launchd / 数据文件
   ./scripts/build.sh           # 纯构建：xcodegen → xcodebuild → build/（不装系统、不改 /Applications）
   ./scripts/test.sh            # 自动化测试：Swift 单测 + node 契约测试
   ./scripts/package.sh         # 组合入口（可选）：构建 + 补 plist + ad-hoc 签名 + 装到 /Applications + launchd
   ```

   只验证代码不需要 `package.sh`：`doctor.sh` → `build.sh` → `test.sh` 即全部所需，不改动系统（不写 /Applications、不注册 launchd）。`package.sh` 会安装到 /Applications 并注册每 10 分钟一次的 launchd 刷新任务。

   依赖：Xcode（支持 WidgetKit 的 SDK）、node（merge 脚本与 node 测试用）、`ccusage` 在 PATH（nvm/fnm/volta/mise/bun 安装的 node 亦可，`scripts/env.sh` 会自动探测；也可用 `CCUSAGE_BIN` 显式指定）。
4. 验证：门禁三层 = ① `./scripts/package.sh` 构建成功（0 error）；② 单元测试 `xcodegen generate && xcodebuild test -project CCUsageWidget.xcodeproj -scheme CCUsageWidgetApp -destination 'platform=macOS,arch=arm64' CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM=""`（Tests/CCUsageCoreTests，覆盖格式化、解码回退、双语文案键对齐）；③ 按 README「构建与安装」手动验证受影响 surface（卡片渲染截图、明细窗口）。PR 中附验证记录。GitHub Actions（macos-15）对 push/PR 自动跑 ② 的等价门禁。
5. 提交信息：Conventional Commits（`feat:` / `fix:` / `docs:` 等）。
6. 发起 PR，按模板填写：动机、变更内容、验证方式、关联 issue。

## 代码要求

- 风格：以仓库现有 Swift / SwiftUI 代码风格为准。
- 测试：bug 修复附可复现步骤与修复后验证记录；新功能附核心路径的手动验证说明。
- 文档：行为变化同步更新 README / CHANGELOG；踩到的新坑在 PR 描述中说明（维护者会归档进开发手记）。
- 新增依赖：在 PR 中说明用途、许可证、维护状态，以及是否可用现有依赖替代。

## AI 辅助贡献

接受 AI 辅助的贡献。建议在 PR 描述中一行说明 AI 工具与参与程度（不强制）。
你对提交内容负最终责任：能解释意图、能演示验证。AI 生成代码适用同一验证门禁。
详见 [AI_POLICY.md](AI_POLICY.md)。

## Review 与合并

- 维护者 review 关注：正确性、范围、验证、文档、安全、许可证。
- PR 久无回应（约 30 天）可能被关闭，理由会注明；随时可 ping 维护者。
- 合并策略：squash merge，一个 PR 一个提交。

## 获取帮助

- Issue：https://github.com/biexuxiaoyao/ccusage-widget/issues
