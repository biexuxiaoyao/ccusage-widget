<!-- 中英双语：中文为主（与 README.md 默认语言一致），英文括注面向国际贡献者。 -->
<!-- Bilingual: Chinese primary (matching README.md), English in parentheses for international contributors. -->

## 动机与关联 (Motivation & related issue)

- 关联 issue：#（例如 Closes #123 / Refs #123）
- 这个 PR 解决什么问题、为什么：

## 变更内容 (Changes)

- 主要变更：
- 影响范围（模块/公共 API/配置）：
- 是否包含破坏性变更：是 / 否（说明迁移方法）

## 验证清单 (Verification checklist)

<!-- 写实际执行过的验证，附命令与结果摘要；未执行标"未验证"。 -->
<!-- Record what you actually ran, with command and result summary; mark "未验证/UNVERIFIED" if not run. -->
- [ ] `./scripts/doctor.sh` 通过（无 FAIL；结果摘要：）(doctor passed)
- [ ] `./scripts/build.sh` 构建通过（0 error；结果摘要：）(build passed)
- [ ] `./scripts/test.sh` 测试通过（Swift 单测 + node 契约测试）(tests passed)
- [ ] 手动验证受影响 surface：卡片渲染 / 状态窗 / 明细窗口 / 数据层，按变更范围勾选并附说明 (manual verification of affected surfaces)
- 新增/修改的验证覆盖：

## 文档与治理 (Docs & governance)

- [ ] CHANGELOG `[未发布]` 已更新（行为变化时必填）(CHANGELOG updated for behavior changes)
- [ ] 双语 strings 键一致：改 UI 文案时 `Localization/zh-Hans.lproj` 与 `en.lproj` 键集对齐（单测覆盖）(bilingual string keys aligned)
- [ ] 治理文件变更（`.github/` / AGENTS.md / LICENSE）已说明原因 (governance file changes explained)
- [ ] `docs/data-contract.md` 已同步（改 usage.json / refresh-state.json 数据字段时）(data contract synced for data-field changes)
- 新增依赖说明（用途/许可证/维护状态，无则填"无"）：

## AI 辅助声明（可选）(AI assistance — optional)

- 使用的 AI 工具与参与程度：
- 我对内容负最终责任，能解释意图并演示验证：是

## 维护者检查区（贡献者可留空）(Maintainer area — leave blank)

- [ ] 范围与描述一致
- [ ] 治理文件变更已审查（AGENTS.md / .github/ 等）
- [ ] 敏感信息检查通过
