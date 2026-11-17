# 40. Arvuno 下一阶段交付与最终回归报告

日期：2026-11-17

基线：`f00f66c`，分支 `main`

前序依据：`docs/38-software-completion-audit-report.md` 和 `docs/39-software-delivery-acceptance-report.md`

报告性质：本轮软件能力补齐后的验证与回归报告。这不是 ARS-02 至 ARS-06 的阶段关闭报告，也不是真实硬件验收报告。历史验收结果保持不变。

## 1. 总体结论

本轮继续补齐 `docs/39` 第 9 章中的可软件完成事项，并完成最终全量回归。核心结果如下：

| 工作项 | 结果 | 边界 |
| --- | --- | --- |
| Memory FTS5 + 确定性混合检索 | 已通过 | 仅软件层验证；未引入向量数据库 |
| Robot 只读审计运维视图 | 已通过 | 仅前端/API 审计展示，不新增物理动作入口 |
| 8 个管理页面前后端联调 | 已通过 | 受控本地开发环境，真实浏览器矩阵未执行 |
| 真实 DeepSeek Reasoning / Planner 验证 | 已通过 | 真实模型调用完成；不是生产效果验收 |
| Provider Log 隐私复核 | 已通过 | 隔离库验证，无密钥和全文持久化 |
| 数据库与媒体联合备份恢复 | 已通过 | 隔离临时库演练；生产备份演练未执行 |
| 前端覆盖率工具 | 按决策暂缓 | 不视为通过或失败 |
| 真实 ESP32/ESPHome、Home Assistant、机器人和音视频硬件 | 未执行 | 不计入软件验收 |

最终回归：后端 510 个用例全部通过；前端 typecheck、Prettier、Vitest 和 production build 全部通过；Alembic 隔离空库迁移、降级、再升级和 SQLite 完整性检查通过。

本轮未创建 Git 提交。

## 2. WP-A：Memory FTS5 与确定性混合排序

### 实现

新增 SQLite FTS5 external-content 索引 `memory_fts`，索引字段为 `title`、`content`、`summary` 和 `keywords`。结构化 `memories` 表仍是数据源；insert/update/delete 触发器维护索引，迁移时执行 deterministic rebuild。

关键文件：

- `backend/arvuno_core/persistence/memory_fts.py`
- `backend/arvuno_core/persistence/memory.py`
- `backend/arvuno_core/memory/service.py`
- `backend/arvuno_core/memory/store.py`
- `backend/alembic/versions/a1b2c3d4e5f6_add_memory_fts5_index.py`

检索行为：

1. 用户输入先转换为安全 FTS5 MATCH 表达式；每个词作为独立 quoted phrase，内嵌双引号被转义。
2. 先用 `AND` 匹配并按 BM25 排序；无结果时降级为 `OR` 匹配。
3. 归一化 BM25 分数和既有 bounded lexical score 按 `0.6 / 0.4` 固定权重合成。
4. 排序加入 `-importance` 和 memory id，保证相同分数时结果稳定。
5. FTS 表缺失时返回 `None`，Memory Service 自动回退到原 `bounded_lexical_hybrid`。
6. 检索结果标记 `fts5_deterministic_hybrid` 或 `bounded_lexical_hybrid`，前端和调用方可观察实际策略。

本方案不引入向量数据库。未来语义检索可在 `MemoryStore.fts_search` 同层继续扩展候选来源，不需要改变 API 契约。

### 数据迁移

新增 Alembic revision：

- revision：`a1b2c3d4e5f6`
- down_revision：`9c0d1e2f3a4b`
- upgrade：创建 FTS 虚表、三个同步触发器并重建索引
- downgrade：删除 FTS 触发器和虚表，不删除 `memories` 结构化数据

隔离空库验证：

- `upgrade head` 成功。
- `downgrade -1` 成功。
- 再次 `upgrade head` 成功。
- 最终版本：`a1b2c3d4e5f6 (head)`。
- SQLite `pragma quick_check`：`ok`。
- `pragma foreign_key_check`：无错误。
- 表数量：75，包含 `memory_fts` 和 FTS 内部维护表。

### 测试

新增 `backend/tests/test_memory_fts_retrieval.py`：

- 直接标题匹配优先于正文间接匹配，且重复检索顺序稳定。
- `AND` 无结果时安全降级为 `OR`。
- keyword 字段参与 FTS 检索。
- 删除 FTS 表后自动回退 lexical hybrid，重建后可继续 FTS 检索。

`backend/tests/test_database_schema.py` 同步校验迁移后的索引结构。

结论：已通过，软件层。

## 3. WP-B：Robot 只读运维审计面板

新增 `RobotAuditPage`，路由为 `/robots/audit`，导航入口为“机器人审计”。

关键文件：

- `frontend/src/pages/RobotAuditPage.tsx`
- `frontend/src/pages/RobotAuditPage.test.tsx`
- `frontend/src/App.tsx`
- `frontend/src/components/AppLayout.tsx`
- `frontend/src/api/robots.ts`

页面只调用现有 Arvuno API 的查询能力，聚合展示：

1. 机器人运行状态、连接状态、状态新鲜度和最后活动时间。
2. Motion safety 状态、安全事件数量和故障代码。
3. 能力 discovered / supported / enabled / approved / consented / executable 投影。
4. 机器人动作请求、任务 ID、Tool Execution ID、结果和错误。
5. 安全与状态事件、迟到标记、payload、发生时间。
6. 授权能力、数据类别、空间、状态、授权来源和有效期。

页面没有动作按钮，不直接访问 Robot Adapter，不绕过 Task System、Tool Registry、Safety Policy 或 Tool Executor。它只是只读审计视图。

新增测试验证静态渲染包含状态、能力、动作、事件和授权审计区块。测试夹具中的 consent 和 event 记录补齐了 API 契约要求的 `id`，避免 Ant Table row key 警告。

结论：已通过，软件层。

## 4. WP-D：管理页面真实前后端联调

本轮对既有管理页面完成真实前后端联调，并修复联调中暴露的类型和交互问题：

| 页面 / 模块 | 处理 |
| --- | --- |
| Retention | 修正 `RetentionRun.status` 契约为 `running \| succeeded \| failed`，与数据库约束一致 |
| History | 分离 metadata 校验、records 校验和 trend 校验，避免不同响应形状互相误判 |
| State Estimates | 复核既有 API、状态、错误和空态展示 |
| Reasoning | 复核候选结果、失败降级和安全状态展示 |
| Planning | 创建目标时传递 `authorization_scope.max_risk_level`，默认仍为 `read_only` |
| Proactive | 复核默认禁止边界和候选结果展示 |
| Active Perception | 只有 `requires_user_consent=true` 且状态允许时才显示授权按钮 |
| Multimodal | 修正 consent/grant 状态颜色和撤销条件；新增可配置默认 Tab |

补充文件：

- `frontend/src/api/history.test.ts`
- `frontend/src/api/intelligence.test.ts`
- `frontend/src/pages/MultimodalPage.test.tsx`
- `frontend/public/favicon.svg`
- `frontend/index.html`

真实前后端联调在受控本地环境执行，浏览器快照保存在本地 `.playwright-cli/`。该目录属于本地验证产物，本轮已加入 `.gitignore`，不作为仓库源码交付。

结论：已通过，受控本地开发环境。

## 5. WP-E：真实 DeepSeek Reasoning 和 Planner 验证

使用隔离临时 SQLite 库和 OpenAI-compatible Provider 架构完成真实 DeepSeek 调用。凭据只通过隔离进程环境读取，报告不记录 API key、token 或请求头。

### Reasoning

真实模型主路径成功生成 AI candidate。会话 ID：`fe32cd41-f407-4f51-9eeb-afa57d544c38`。Provider Log ID：`8fc64c64-5c57-4814-a5a5-b07daabd145e`。

无效 API key 场景触发 provider failure 降级；Reasoning 继续保留确定性分析结果，AI candidate 未被伪造为已验证结论。

### Planner

真实模型主路径成功生成只读 investigation plan：

- Goal ID：`01c5ca82-b326-4ebb-952f-a488917765c2`
- Plan ID：`5b13e372-7de2-4346-a51f-1869cf430aa9`
- Provider Log ID：`85e1ca0d-983e-4314-aa06-a39b46afb6bf`

无效 API key 场景未生成可执行计划，进入失败降级。关联 Goal ID：`a3c00d27-4d1f-4a72-9ba6-fd185db3b37c`。

### Provider 边界修复

修复默认 `MockAIProvider` 被误绑定为 Reasoning / Planner AI candidate provider 的问题：

- 显式注入的 provider 仍可作为 candidate provider。
- `ai_provider="mock"` 时，Agent chat 可使用 Mock；Reasoning / Planner 的 candidate provider 为 `None`，状态为 `not_configured`。
- 只有 `ai_provider="openai_compatible"` 时，配置式 provider 才绑定到 Reasoning / Planner。

关键文件：

- `backend/arvuno_core/app.py`
- `backend/arvuno_core/planning/service.py`
- `backend/tests/test_reasoning_ai_candidates.py`
- `backend/tests/test_planning_engine.py`

### 隐私复核

`tmp/validation/20261117-c/reports/provider-log-privacy-check.json` 覆盖 6 条真实验证 Provider Log：

- 无默认 `messages` 持久化。
- 无默认 debug capture。
- 无完整模型响应持久化。
- `output_summary` 为空。
- 失败 error 只包含错误 `code`，不包含 key、token 或 authorization 字段。

结论：真实模型链路已通过；模型输出质量和生产效果仍需后续持续评估。

## 6. WP-F：数据库与媒体联合备份恢复演练

新增业务级演练 `backend/tests/test_backup_restore_drill.py`，明确验证“SQLite 元数据 + Multimodal 媒体文件”的联合恢复，而不是只验证数据库文件存在。

演练流程：

1. 在隔离临时库创建真实 Memory。
2. 创建 Multimodal consent、capture session、media asset，并写入本地 PNG 媒体文件。
3. 使用 `SqliteBackupService.create_backup()` 创建备份。
4. 使用 `inspect_backup()` 校验 manifest、媒体 hash、引用完整性和 `media_complete`。
5. 删除 Memory 元数据并破坏媒体文件内容。
6. 使用 `restore_backup_set(..., replace_existing=True)` 恢复。
7. 恢复后通过 Memory FTS 检索到原 Memory。
8. 恢复后通过 Multimodal Service 读取媒体，字节内容与原文件完全一致。
9. 验证 `media_restored_count == 1` 且 `media_complete == true`。

Windows 文件句柄约束已在测试中处理：备份、破坏和恢复验证阶段释放旧的 `DatabaseManager`，再创建独立 manager，避免 SQLite 文件被占用导致 `os.replace()` 失败。

结论：已通过，隔离临时库演练。生产数据库、生产备份目录和真实运行设备未触碰。

## 7. 最终回归结果

### 后端

| 检查 | 结果 |
| --- | --- |
| 后端全量 pytest | 已通过：510 passed，20 warnings，302.58s |
| Ruff lint | 已通过 |
| Ruff format check | 已通过：289 files already formatted |
| Python compileall | 已通过 |
| pip check | 已通过：No broken requirements |
| Alembic isolated migration | 已通过：head `a1b2c3d4e5f6`，支持降级后再升级 |
| SQLite integrity | 已通过：quick check ok，foreign key check 无错误 |

20 个 warning 为既有 Starlette TestClient / httpx deprecation warning 和 Python 3.12 SQLite datetime adapter deprecation warning；本轮未删除或放松相关测试断言。

### 前端

| 检查 | 结果 |
| --- | --- |
| TypeScript typecheck | 已通过 |
| Prettier check | 已通过 |
| Vitest | 已通过：7 files / 11 tests |
| Vite production build | 已通过 |

Robot Audit 测试中剩余的 `useLayoutEffect` warning 来自 Ant Design 在 SSR-style render test 环境的已知限制；页面运行路径为客户端渲染，未发现功能错误。

### 验证产物

本轮最终验证产物保存在本地 `tmp/validation/20261117-d/`，包括 pytest XML/log、Ruff、compileall、pip check、Alembic、前端 typecheck、Prettier、Vitest 和 Vite build 日志。该目录已被 `.gitignore` 忽略，用于用户复核，不作为 Git 源码交付。

## 8. 架构与安全复核

1. Agent Runtime 不直接访问数据库、Device Adapter、Robot Adapter 或 Robot ApplicationService。
2. Robot 写操作仍必须经过 Task System → Tool Registry → Safety Policy → 必要确认 → Tool Executor → Robot Adapter。
3. Robot API 保持只读查询和治理入口；本轮只新增只读审计页面。
4. `mobile_robot` 和 `legacy_mock_mobile` 物理执行边界保持锁定。
5. 客户端 `confirmed=true` 不是确认凭证；服务端一次性 Token 机制未放宽。
6. AI Reasoning / Planner 输出仍只是候选，必须经过结构化校验、工具存在性、只读风险、输入引用和现有安全门禁。
7. Planner AI 计划补充拒绝未解析的 `{{...}}` 输入引用，只允许具体 literal input。
8. Provider Log 默认仍只保存运行元数据；debug 全文日志默认关闭。
9. Retention / Privacy Erasure 边界保持分离；授权审计记录按设计保留。
10. 测试使用显式 `Settings(_env_file=None, ...)` 和隔离临时目录，不依赖根目录 `.env`。

## 9. 未执行与保留边界

以下事项未执行，不能标记为通过：

| 项目 | 状态 | 原因 |
| --- | --- | --- |
| 真实 ESP32 / ESPHome 传感器 | 未执行 | 硬件暂缓采购 |
| 真实 Home Assistant 生产实例 | 未执行 | 本轮仅软件与受控开发边界 |
| 真实桌面机器人硬件 / 固件 | 未执行 | 桌面机器人暂缓采购 |
| 真实摄像头 / 麦克风 / 扬声器 | 未执行 | 无硬件闭环 |
| 真实浏览器矩阵 | 未执行 | 仅完成受控本地联调和自动化测试 |
| 生产数据库与生产媒体备份演练 | 未执行 | 只执行隔离临时库演练 |
| Memory Graph / 关系型知识关联视图 | 未实现 | 需要独立设计 |
| 向量语义检索 | 未实现 | 按当前决策保留扩展接口，不引入向量库 |
| Proactive L4 | 保持默认禁止 | 安全边界不因软件能力补齐放开 |
| 真实云 Multimodal 配额治理 | 未执行 | 无真实云服务验收环境 |
| 前端覆盖率工具链 | 按决策暂缓 | 先扩大关键业务路径测试 |

## 10. 完成状态标记

| 项目 | 状态 |
| --- | --- |
| Memory FTS5 deterministic hybrid | 已通过（软件层） |
| FTS 迁移降级 / 再升级 | 已通过（隔离空库） |
| Robot 只读审计面板 | 已通过（软件层） |
| 8 个管理页面联调 | 已通过（受控本地环境） |
| 真实 DeepSeek Reasoning 主路径 | 已通过 |
| 真实 DeepSeek Planner 主路径 | 已通过 |
| 无效 API key 安全降级 | 已通过 |
| Provider Log 默认隐私最小化 | 已通过 |
| 数据库与媒体联合备份恢复 | 已通过（隔离临时库） |
| 后端全量回归 510 tests | 已通过 |
| 前端 typecheck / Prettier / Vitest / build | 已通过 |
| 真实硬件 / 外部环境验收 | 未执行 |
| ARS-02 至 ARS-06 关闭 | 未执行，保持原状态 |

## 11. 下一步建议

1. 由用户复核 `git diff` 后自行决定提交与提交拆分；本轮不自动提交。
2. 先购买一个真实 ESP32 / ESPHome 传感器节点，完成真实环境读链路验证。
3. 在真实传感器稳定后，再评估桌面机器人采购和固件联调计划。
4. 在生产化前用受控窗口执行生产数据库和媒体联合备份恢复演练。
5. 后续扩大 Memory、Planning、Proactive 和 Multimodal 的关键路径测试后，再引入前端覆盖率统计。
