# 41. 硬件就绪审查与手动测试指南

日期：2026-12-19

基线：`87baeba`，分支 `main`

目标：把项目推进到“软件侧只差接入真实硬件”的状态：日常可正常运行，硬件到手后按固定步骤即可手动测试。

本报告不是硬件验收报告，不关闭 ARS-02 至 ARS-06，也不把 Mock、Simulator 或配置准备描述为真实硬件能力。

## 1. 审查结论

软件主链路已经完整：

- FastAPI + React 控制台可启动，数据库迁移正常。
- Mock 设备、观测管道、状态估计、环境上下文、事件、任务、工具执行、安全门禁、Memory、Reasoning、Planning、Proactive、Multimodal 治理、Robot 模拟链路都有代码和自动化测试。
- 后端 512 个测试（本轮全量回归）、前端 typecheck / Prettier / Vitest / build 均通过；上一轮 510 个用例的记录见 `docs/40-next-phase-validation-report.md`。
- 真实 DeepSeek Reasoning / Planner 主路径、无效 API key 降级、Provider Log 隐私、隔离库备份恢复演练均已有验证记录。

本次实际启动检查：

| 检查 | 结果 |
| --- | --- |
| 后端启动 | 通过，监听 `127.0.0.1:8000` |
| `/health` | 通过，version `0.1.0` |
| 数据库 | 通过 |
| Mock Adapter | healthy |
| HA Adapter | disconnected；本机 Docker 版 HA 已启动，但尚未完成初始化和令牌更新 |
| 设备总数 | 7（6 个 Mock + 1 个 HA 投影） |
| 前端 | 可构建，开发服务器可启动 |

结论：**软件侧已经具备“只差硬件”的基础**，但缺少一套让硬件到手后不需要临时写配置、不需要改代码的接入包。本轮补齐的就是这一层。

## 2. 距离“只差硬件”的实际缺口

| 缺口 | 处理 |
| --- | --- |
| 没有 ESPHome 传感器节点配置 | 新增 `hardware/sensor-node-esphome/`，含 SHT31/DHT22 两套 YAML、接线、BOM、刷机、HA 采用、Arvuno 配置和 H1-H11 验收步骤 |
| 没有真实 Home Assistant 部署说明 | 新增 `deploy/home-assistant/`，含 Docker Compose、HA OS 选择建议、长期令牌、网络和备份说明 |
| 硬件接入前无法快速确认 HA 实体 ID | 新增 `scripts/ha-discover.ps1` |
| 没有一键启动和运行状态检查 | 新增 `scripts/start-all.ps1`、`scripts/stop-all.ps1`、`scripts/status.ps1` |
| 没有硬件就绪检查 | 新增 `scripts/hardware-readiness.ps1`，自动检查 H1-H9，提示 H10/H11 手动断线/恢复 |
| 后端和 Vite 默认只监听 `127.0.0.1`，手机无法访问 | 新增 `start-all.ps1 -Lan`，后端绑定 `0.0.0.0`，Vite 绑定 `0.0.0.0`，CORS 自动加入局域网地址 |
| 前端 API 地址写死 `127.0.0.1:8000`，手机打开会连错 | 前端在非 loopback 页面自动使用当前页面 origin，Vite 代理 `/api`、`/health`、`/docs` |
| HA 客户端可能走系统代理，导致本地 HA 返回 502 | 新增 `ARVUNO_HOME_ASSISTANT_TRUST_ENV`，默认 `false`，本地 HA 绕过系统代理 |
| 桌面机器人协议文档与后端契约不一致 | 后端 `robots/protocol.py` 是当前唯一权威契约；机器人硬件仍是独立子项目，未纳入本轮“只差硬件”的基线 |

## 3. 硬件就绪的定义

满足以下条件，就可以认为“只差硬件”：

1. 后端、前端、数据库能在一台 Windows 机器上正常启动。
2. Home Assistant 已安装并可达，长期令牌已创建。
3. ESP32 节点有可刷的 ESPHome 配置，接线图和 BOM 明确。
4. HA 采用节点后，Arvuno 能按 allowlist 读取实体。
5. 手机在同一 Wi-Fi 下能打开控制台并看到设备、观测、状态估计。
6. 有一条可重复执行的 H1-H11 验收路径。
7. 写操作默认关闭；如需测试执行器，有明确的开发态开启步骤和安全边界。
8. 机器人和真实音视频硬件有明确的“暂未纳入”或独立验收路径，不混入传感器验收。

## 4. 硬件到手后的操作顺序

### 4.1 准备 Home Assistant

当前电脑已经安装 Docker Desktop 29.x，但默认没有启动、也没有加入 PATH。按 `deploy/home-assistant/README.md` 启动 Docker Desktop、补 PATH 后执行 `docker compose up -d`。Compose 默认使用端口映射 `8123:8123`，这是 Windows Docker Desktop 上最稳的方式；NAS 或 Linux 上可以按注释切 host 网络。

如果后续迁移到 NAS，只要把 `deploy/home-assistant/config/` 整个目录迁过去，再用同一份 Compose 启动即可。HA OS / HA Green 仍然是长期最省事的选择，但不是当前必须项。

验证：

```powershell
Invoke-RestMethod -Uri "http://127.0.0.1:8123/api/"
```

创建长期访问令牌后，用脚本写入 `.env`，避免手动改文件：

```powershell
.\scripts\set-ha-token.ps1 -BaseUrl "http://127.0.0.1:8123"
```

脚本会提示输入 Token，不会把 Token 写进命令历史。

### 4.2 刷传感器节点

按 `hardware/sensor-node-esphome/README.md` 接线、刷机、采用到 HA，并把实体重命名为固定 ID，例如：

```text
sensor.living_room_temperature
sensor.living_room_humidity
binary_sensor.living_room_motion
binary_sensor.living_room_door
```

### 4.3 配置 Arvuno

编辑 `.env`：

```text
ARVUNO_HOME_ASSISTANT_URL=http://192.168.0.104:8123
ARVUNO_HOME_ASSISTANT_TOKEN=<长期令牌>
ARVUNO_HOME_ASSISTANT_TRUST_ENV=false
ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS=["sensor.living_room_temperature","sensor.living_room_humidity","binary_sensor.living_room_motion","binary_sensor.living_room_door"]
ARVUNO_HOME_ASSISTANT_WRITE_ENABLED=false
```

用下面命令确认实际实体 ID，避免手写错：

```powershell
.\scripts\ha-discover.ps1 -Filter living_room
```

### 4.4 启动并检查

```powershell
.\scripts\start-ha.ps1
.\scripts\stop-all.ps1
.\scripts\start-all.ps1
.\scripts\status.ps1
.\scripts\hardware-readiness.ps1
```

打开：

- 控制台：`http://127.0.0.1:5173`
- API 文档：`http://127.0.0.1:8000/docs`

在控制台依次检查：

1. **系统概览**：数据库、Mock、HA 适配器状态。
2. **设备**：真实实体是否出现，是否在线。
3. **环境**：设备在线数、空间归属。
4. **状态投影**：温湿度是否 `observed`，门磁/人体是否有状态。
5. **事件**：设备状态变化是否有时间线。

### 4.5 手机访问

```powershell
.\scripts\start-all.ps1 -Lan
```

脚本会打印局域网地址，例如 `http://192.168.0.104:5173`。手机连同一 Wi-Fi 打开即可。

注意：

- 首次需要在控制台 **设置** 页输入 `ARVUNO_API_TOKEN`。
- 如果手机打不开，在管理员 PowerShell 运行 `.\scripts\start-all.ps1 -Lan -OpenFirewall`。
- 手机摄像头/麦克风属于安全上下文要求，`http://<局域网 IP>` 会被浏览器视为不安全来源；需要 HTTPS 或仅在本机 `localhost` 测试。设备监控、设备详情、任务、事件等页面不受影响。

## 5. 手动测试矩阵

### 5.1 传感器读链路

| 编号 | 操作 | 预期 |
| --- | --- | --- |
| H1 | 给 ESP32 上电，查看 HA 设备页 | 节点在线，IP 可见 |
| H2 | HA 采用 ESPHome 设备 | 设备出现在 HA |
| H3 | HA 开发者工具查看状态 | 温湿度、门磁、PIR 有值 |
| H4 | `GET /api/devices` | allowlist 内实体全部出现 |
| H5 | `GET /api/devices/{id}` | `latest_state` 非空 |
| H6 | 查看设备详情 | `observed_at_source` 有值 |
| H7 | 查看 `observed_at` | 近期时间，时区正确 |
| H8 | 查看属性/环境页 | 温度 `°C`、湿度 `%RH` |
| H9 | 查看状态投影 | 温湿度 `observed`，门磁/人体有状态 |
| H10 | 断开节点 Wi-Fi/电源 | Arvuno 设备变 unavailable，事件有时间线 |
| H11 | 恢复供电/Wi-Fi | 自动恢复在线并重新同步 |

### 5.2 执行器写链路（可选，开发态）

传感器验收通过后，如果需要测试灯/开关：

1. 确认实体在 allowlist 内，并且风险等级为 `low_risk`。
2. 仅在 development 环境设置 `ARVUNO_HOME_ASSISTANT_WRITE_ENABLED=true`。
3. 重启后端。
4. 在控制台或 API 发起 `control_device`，`medium_risk` 动作需要一次性确认 Token。
5. 测试完立即改回 `false`。

生产环境会直接拒绝 `ARVUNO_HOME_ASSISTANT_WRITE_ENABLED=true`。不要为了测试把门锁、高风险设备或任意系统命令接入。

## 6. 本轮代码变更

| 文件 | 变更 |
| --- | --- |
| `backend/arvuno_core/config.py` | 新增 `home_assistant_trust_env`，默认 `false` |
| `backend/arvuno_core/devices/home_assistant.py` | HA 客户端按配置决定是否使用系统代理 |
| `backend/tests/test_home_assistant_adapter.py` | 新增代理绕过测试 |
| `.env.example` | 补充 `ARVUNO_HOME_ASSISTANT_TRUST_ENV` |
| `backend/arvuno_core/app.py` | HA 启动同步失败改为简洁 warning，不再输出整段堆栈 |
| `backend/arvuno_core/devices/home_assistant.py` | 保留功率、电量、电流、电压、压力、PM2.5、AQI、电池属性 |
| `frontend/src/utils/api-config.ts` | 非 loopback 页面自动使用当前 origin |
| `frontend/src/utils/api-config.test.ts` | 覆盖局域网/localhost 选择 |
| `frontend/vite.config.ts` | 支持局域网 host，代理 `/api`、`/health`、`/docs` |
| `scripts/start-all.ps1` | 一键启动、局域网模式、防火墙提示 |
| `scripts/stop-all.ps1` | 停止本次启动的进程树 |
| `scripts/status.ps1` | 输出后端、数据库、适配器、前端、硬件路径状态 |
| `scripts/ha-discover.ps1` | 列出 HA 实体并生成 allowlist 建议 |
| `scripts/hardware-readiness.ps1` | H1-H9 自动检查，H10/H11 手动提示 |
| `scripts/start-ha.ps1` / `stop-ha.ps1` | 启动 Docker Desktop 和 HA 容器 / 停止 HA 容器 |
| `scripts/set-ha-token.ps1` | 安全写入 HA 长期令牌和 URL 到 `.env` |
| `hardware/sensor-node-esphome/` | SHT31/DHT22 配置、secrets 示例、接线/BOM/刷机/验收 |
| `deploy/home-assistant/` | 真实 HA 部署说明和 Compose |
| `docs/41-hardware-readiness-and-manual-test-guide.md` | 本报告 |
| `docs/42-home-appliance-and-sensor-onboarding.md` | 家电/传感器接入条件、选型和 Arvuno 映射 |

## 7. 验证

本轮修改后的验证命令：

```powershell
cd backend
..\.venv\Scripts\python.exe -m pytest tests/test_home_assistant_adapter.py -q
..\.venv\Scripts\python.exe -m ruff check .
..\.venv\Scripts\python.exe -m ruff format --check .

cd ..\frontend
pnpm typecheck
pnpm format:check
pnpm test
pnpm build
```

本轮全量回归结果：

```text
512 passed, 20 warnings in 317.89s
```

20 个 warning 为既有 Starlette TestClient / httpx deprecation 和 Python 3.12 SQLite datetime adapter deprecation，本轮未引入新 warning。

## 8. 仍然依赖硬件的部分

| 项目 | 状态 |
| --- | --- |
| ESP32 / ESPHome 节点真实 Wi-Fi、断线重连、时钟 | 等硬件 |
| HA 发现真实 ESPHome 设备 | 等硬件 |
| 温湿度/门磁/PIR 真实读数质量 | 等硬件 |
| 执行器真实写操作 | 等硬件 + 显式开发态开启 |
| 摄像头/麦克风/扬声器 | 等硬件 + HTTPS/浏览器矩阵 |
| 桌面机器人硬件、固件、物理安全 | 独立子项目，未纳入本轮 |
| 生产备份、真实浏览器矩阵、真实云 Multimodal 配额 | 未执行 |

## 9. 已确认的边界

1. 第一批硬件是 ESP32/ESPHome 传感器 + Home Assistant；桌面机器人暂缓，本地电脑作为输入和控制面板。
2. “随时随地”按同一 Wi-Fi 下的手机/平板访问处理，不做外网远程访问。
3. Home Assistant 先跑在当前电脑的 Docker，后续可能迁移到家里电脑或 NAS。
4. 传感器和家电会逐步增加，不局限于温湿度/人体/门磁；空调、电视、冰箱、洗衣机的接入条件见 `docs/42-home-appliance-and-sensor-onboarding.md`。

本轮已完成局域网访问、Docker 版 HA 部署说明和家电接入选型清单。下一轮如果需要外网远程访问或机器人固件，再单独设计，不改变当前边界。
