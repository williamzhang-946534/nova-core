# Home Assistant 本地部署

这个目录用于在真实硬件到位前把 Home Assistant 准备好。`deploy/home-assistant-demo` 是历史 Demo 配置，会生成假实体，不适合作为真实传感器验收环境。

## 1. 选择运行方式

| 方式 | 适用 | ESPHome 加载项 | 备注 |
| --- | --- | --- | --- |
| HA OS / HA Green / 树莓派 | 推荐，最省事 | 支持 | mDNS、发现、备份都最完整 |
| HA Container（Docker） | 已有 Docker 的电脑/NAS | 不支持 | 需要单独运行 ESPHome CLI 或 ESPHome Web |
| HA Core | 开发/调试 | 不支持 | 需要自己管理 Python 环境 |

如果目标是“硬件到手就能测”，优先选 HA OS / HA Green；如果只想在这台 Windows 电脑上先跑起来，用 HA Container。

## 2. Docker 方式

当前仓库的 `compose.yaml` 默认使用 `ports: 8123:8123`，这是 Windows Docker Desktop 上最稳的方式。Linux/NAS 或 HA OS 上如果需要 mDNS 自动发现，可以按注释切换为 `network_mode: host`。

```powershell
cd E:\williamzhang\zzh\zzh-personal-project\nova\deploy\home-assistant
docker compose up -d
docker compose logs -f homeassistant
```

也可以直接用仓库脚本：

```powershell
.\scripts\start-ha.ps1
.\scripts\stop-ha.ps1
```

当前这台电脑的 Docker Desktop 安装在 `D:\Program Files\Docker`，但 `docker` 不在 PATH。可以先把 bin 目录加入当前 PowerShell：

```powershell
$env:PATH = 'D:\Program Files\Docker\Docker\resources\bin;' + $env:PATH
docker version
```

首次启动后打开 `http://<电脑 IP>:8123` 完成初始化：

1. 创建管理员账号。
2. 设置名称、时区（Asia/Shanghai）和单位。
3. 关闭不需要的匿名遥测。
4. 在 **设置 -> 设备与服务** 确认 ESPHome 集成可用。

当前这台机器已经安装 Docker Desktop 29.x，只是默认没有启动、也没有加入 PATH。启动 Docker Desktop 并补 PATH 后即可继续。

验证容器：

```powershell
docker ps --filter name=homeassistant
Invoke-WebRequest -Uri "http://127.0.0.1:8123/" -UseBasicParsing
```

`/api/` 在未带 Token 时返回 401 是正常的；首次打开 `http://127.0.0.1:8123/` 会进入 HA 初始化向导。

家电和传感器的接入条件、品牌选择和 Arvuno 实体映射见 `docs/42-home-appliance-and-sensor-onboarding.md`。

## 3. 创建 Arvuno 使用的长期令牌

1. 打开 HA 的 **个人资料 -> 安全**。
2. 创建 **长期访问令牌**，名称写 `arvuno-core`。
3. 在项目根目录运行 `.\scripts\set-ha-token.ps1 -BaseUrl "http://127.0.0.1:8123"`，按提示粘贴令牌。
4. 不要把令牌写进任何提交到 Git 的文件。

验证：

```powershell
$headers = @{ Authorization = "Bearer <token>" }
Invoke-RestMethod -Uri "http://127.0.0.1:8123/api/" -Headers $headers
```

## 4. 网络

- HA 和 Arvuno 后端应在同一台机器或同一局域网。
- Arvuno 默认只监听 `127.0.0.1`；手机访问使用 `.\scripts\start-all.ps1 -Lan`。
- HA 不需要公网暴露。ESPHome 节点通过本地 Wi-Fi 连接 HA。
- Windows 防火墙需要放行 TCP 8123（HA）以及 8000/5173（Arvuno），仅限专用网络。

## 5. 数据与备份

- HA 配置目录是 `deploy/home-assistant/config/`，建议定期备份整个目录。
- 升级前先备份，并在维护窗口执行。
- 不要把 `config/` 提交到 Git；目录中的数据库、令牌和设备注册信息都属于本机数据。

## 6. 常见问题

### ESPHome 设备发现不了

- HA Container 不支持加载项，需使用独立 ESPHome 或 ESPHome Web 刷机。
- 确认 ESPHome 节点和 HA 在同一网段，且没有启用 AP 隔离。
- Docker Desktop 的 host 网络需要 4.34+，并在设置中启用。

### 8123 打不开

- 检查容器是否运行：`docker compose ps`。
- 检查端口映射和防火墙。
- 如果使用 host 网络，确认 8123 没有被其他程序占用。

### Arvuno 连不上 HA

- 先用 `Invoke-RestMethod` 验证 `/api/`。
- 确认 `.env` 的 URL 不带结尾斜杠。
- 本机有 Clash 等代理时，保持 `ARVUNO_HOME_ASSISTANT_TRUST_ENV=false`。
