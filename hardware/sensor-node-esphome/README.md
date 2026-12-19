# Nova 传感器节点（ESPHome / ESP32）

这个目录是 Arvuno 第一批真实硬件的接入准备包：一台 ESP32 通过 ESPHome 把温湿度、人体活动和门窗状态接入 Home Assistant，再由 Arvuno 读取并进入 Observation / State Estimation 链路。

本目录只准备软件配置、接线参考和验收步骤，不代表硬件已经验收。实际引脚、供电和传感器型号必须按你手里的开发板和模块复核。

## 1. 范围

第一版节点只做只读感知：

- 温度、湿度。
- 人体活动（PIR）。
- 门窗开合（干簧管/门磁）。
- Wi-Fi 信号、运行时间、IP 地址。

不包含继电器、灯控、电机或任何写操作。Arvuno 的 `ARVUNO_HOME_ASSISTANT_WRITE_ENABLED` 应保持 `false`。

## 2. BOM

| 模块 | 建议型号 | 说明 | 参考价 |
| --- | --- | --- | --- |
| 主控 | ESP32 DevKit（ESP32-WROOM-32 或 ESP32-S3） | 选带 USB 的开发板，方便首次刷机 | 20-50 元 |
| 温湿度 | SHT31（I2C） | 精度高、稳定，推荐 | 15-30 元 |
| 温湿度（低成本） | DHT22 / AM2302 | 便宜但采样慢、易受干扰 | 8-15 元 |
| 人体感应 | AM312 PIR | 3.3-5V，输出高电平有效 | 5-10 元 |
| 门窗 | 干簧管 + 磁铁 | 常闭型，门关闭时导通 | 3-8 元 |
| 电源 | 5V/1A USB 电源 | 与主控匹配 | 10-20 元 |
| 其他 | 杜邦线、面包板、USB 数据线 | 首版可以不打印外壳 | 10-20 元 |

第一版建议用 SHT31；DHT22 配置也保留，方便手里已有模块时直接使用。

## 3. 接线

### 3.1 SHT31 版本

| SHT31 | ESP32 |
| --- | --- |
| VCC | 3V3 |
| GND | GND |
| SDA | GPIO21 |
| SCL | GPIO22 |

### 3.2 PIR / 门磁

| 模块 | ESP32 |
| --- | --- |
| PIR VCC | 5V（AM312 支持 3.3-5V） |
| PIR GND | GND |
| PIR OUT | GPIO27 |
| 门磁一端 | GPIO26 |
| 门磁另一端 | GND |

GPIO26 使用内部上拉。门磁常闭、门关闭时 GPIO26 为低电平；HA 的 `door` 设备类中 `on` 表示打开，所以配置中不反转门磁。若你的门磁是常开型，把 `binary_sensor` 的 `inverted` 改为 `true`。

### 3.3 DHT22 版本

| DHT22 | ESP32 |
| --- | --- |
| VCC | 3V3 |
| GND | GND |
| DATA | GPIO25 |

PIR 和门磁接线与 SHT31 版本相同。

## 4. 刷机

### 方式 A：Home Assistant 的 ESPHome 加载项

1. 在 HA 中安装 **ESPHome Device Builder** 加载项并启动。
2. 新建设备，选择你的 ESP32 板型。
3. 把本目录的 `nova-sensor-node-sht31.yaml`（或 DHT22 版本）内容粘贴进去。
4. 在 ESPHome 的 **Secrets** 中填写 `wifi_ssid`、`wifi_password`、`api_key`、`ota_password`。
5. 先用 USB 线连接，点击 **Install**，选择 **Plug into this computer** 完成首次刷机。
6. 刷机成功后，设备会连接 Wi-Fi，后续可用 OTA。

### 方式 B：独立 ESPHome

```powershell
python -m venv .venv
.\.venv\Scripts\pip install esphome
.\.venv\Scripts\esphome run .\nova-sensor-node-sht31.yaml
```

首次刷机需要 USB 数据线；之后 `esphome run` 会优先走 OTA。

### 4.1 生成 API 加密密钥

```powershell
python -c "import secrets; print(secrets.token_base64(32))"
```

把输出填入 `secrets.yaml` 的 `api_key`。不要提交 `secrets.yaml`。

## 5. Home Assistant 接入

如果 HA 是 Docker Container（没有加载项），不能在 HA 里安装 ESPHome 加载项。用上面的独立 ESPHome CLI 刷机，然后在 HA 的 ESPHome 集成里选择 **添加设备**，手动填节点 IP。

1. 打开 HA 的 **设置 -> 设备与服务 -> ESPHome**。
2. 等待自动发现并点击 **采用**；如果发现不了，手动添加节点 IP。
3. 给设备命名并分配区域，例如 `客厅传感器节点`。
4. 按房间重命名实体，建议：

| 实体 | 建议 entity_id |
| --- | --- |
| 温度 | `sensor.living_room_temperature` |
| 湿度 | `sensor.living_room_humidity` |
| 人体活动 | `binary_sensor.living_room_motion` |
| 门窗 | `binary_sensor.living_room_door` |

5. 在 HA 开发者工具的 **状态** 页面确认实体存在、单位正确、状态会变化。

## 6. 接入 Arvuno

1. 在 HA 的 **个人资料 -> 安全** 创建长期访问令牌。
2. 编辑项目根目录 `.env`：

```text
ARVUNO_HOME_ASSISTANT_URL=http://<HA 地址>:8123
ARVUNO_HOME_ASSISTANT_TOKEN=<长期访问令牌>
ARVUNO_HOME_ASSISTANT_TRUST_ENV=false
ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS=["sensor.living_room_temperature","sensor.living_room_humidity","binary_sensor.living_room_motion","binary_sensor.living_room_door"]
ARVUNO_HOME_ASSISTANT_WRITE_ENABLED=false
```

3. 用脚本确认 HA 实体 ID：

```powershell
.\scripts\ha-discover.ps1 -Filter living_room
```

4. 启动或重启 Arvuno：

```powershell
.\scripts\stop-all.ps1
.\scripts\start-all.ps1
```

5. 运行硬件就绪检查：

```powershell
.\scripts\hardware-readiness.ps1
```

检查会输出 H1-H9 的自动结果，以及 H10/H11 的断线/恢复手动测试提示。再打开：

- `http://127.0.0.1:8000/docs`
- `http://127.0.0.1:5173`

在 **设备**、**环境**、**状态投影** 页面确认真实实体、观测时间和状态估计。

## 7. 验收清单

对应 `docs/25-ars02-real-esphome-acceptance.md` 的 H1-H11：

| 编号 | 验收项 | 操作 | 通过标准 |
| --- | --- | --- | --- |
| H1 | 节点连接 Wi-Fi | 查看 ESPHome 日志和 HA 设备页 | 节点在线，IP 可见 |
| H2 | HA 发现节点 | 设备与服务页面 | ESPHome 设备已采用 |
| H3 | HA 读取真实状态 | 开发者工具 -> 状态 | 温湿度、门磁、PIR 有值 |
| H4 | Arvuno 获取设备 | `GET /api/devices` | 4 个实体都进入 Arvuno |
| H5 | Observation 接收 | `GET /api/devices/{id}` | `latest_state` 存在 |
| H6 | 来源身份正确 | 设备详情 | `observed_at_source` 为 `gateway_state_clock` 或 `poll_clock` |
| H7 | 采集时间正确 | 设备详情 | `observed_at` 为近期时间，时区正确 |
| H8 | 单位标准化 | 设备详情 / 环境页 | 温度 `°C`、湿度 `%RH` |
| H9 | 状态估计刷新 | 状态投影页 | 温度/湿度为 `observed`，门磁/人体有状态 |
| H10 | 断线状态 | 断开节点 Wi-Fi 或电源 | Arvuno 设备变为 unavailable，事件有时间线 |
| H11 | 恢复重同步 | 恢复供电/Wi-Fi | 设备恢复在线，观测重新变新鲜 |

建议在验收记录里写下：节点型号、传感器型号、ESPHome 版本、HA 版本、实体 ID、断线开始/检测/恢复时间、Wi-Fi RSSI、轮询间隔。

## 8. 常见问题

### HA 返回 502 或连接失败

本机如果开着 Clash 等系统代理，`httpx` 默认可能把 `localhost:8123` 也送进代理。Arvuno 现在默认 `ARVUNO_HOME_ASSISTANT_TRUST_ENV=false`，HA 客户端会绕过系统代理；只有确实需要代理访问远程 HA 时才改为 `true`。

### 实体没有进入 Arvuno

- `ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS` 必须是精确的 HA `entity_id`。
- 修改 `.env` 后必须重启后端。
- 用 `.\scripts\ha-discover.ps1 -Filter <关键词>` 对照实际 ID。

### 状态一直 stale

- 检查 HA 实体的 `last_updated` 是否在变化。
- 检查 ESPHome 的 `update_interval` 和 Arvuno 的 `ARVUNO_DEVICE_POLL_INTERVAL_SECONDS`。
- 温湿度建议 30 秒更新；PIR/门磁是事件型，长时间没有变化时 stale 是保守行为。

### DHT22 读数失败

- 确认 DATA 线有 4.7k-10k 上拉到 3V3。
- DHT22 最低采样间隔约 2 秒，不要设置过快。
- 读数持续 `nan` 时换线或换 SHT31。

### 设备连不上 Wi-Fi

首次刷机失败时，ESPHome 会启动名为 `Nova Sensor Node Fallback` 的热点，密码默认 `nova-sensor-setup`。连上后可访问 `192.168.4.1` 重新配置。

## 9. 安全边界

1. 本节点不接入任何执行器，不提供写操作。
2. 不把机器人命令伪装成普通 HA 设备。
3. 不在公网暴露 HA 或 Arvuno；手机测试走局域网。
4. `secrets.yaml`、`.env` 和长期访问令牌不得提交到 Git。
