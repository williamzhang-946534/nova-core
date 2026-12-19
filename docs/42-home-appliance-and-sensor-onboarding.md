# 42. 家电与传感器接入 Home Assistant 的条件

日期：2026-12-19

目标：在购买空调、电视、冰箱、洗衣机等家电前，先判断它们能否接入 Home Assistant，以及接入后 Arvuno 能看到什么、能控制什么。

## 1. 结论先说

**不是只要能连 Wi-Fi 就能接入 HA。** 设备必须满足以下至少一条：

1. HA 有官方或社区集成，并且设备在支持列表内。
2. 设备支持 Matter、Thread、Zigbee、Z-Wave 等标准协议，并且你有对应的协调器或边界路由器。
3. 设备支持本地局域网 API，并且有可用的 HA 集成。
4. 设备只能用红外/射频遥控，那就用红外遥控器 + SmartIR/Broadlink 等方案，但通常没有状态回传。
5. 设备完全不带智能功能，只能加智能插座或继电器做通电/断电和功率监测；这类方案不适合冰箱、洗衣机等有压缩机或程序控制的设备直接断电。

优先级建议：**本地集成 > Matter/Thread/Zigbee > 云集成 > 红外 > 智能插座断电**。

## 2. 不同设备的接入方式

| 设备 | 推荐方式 | 说明 |
| --- | --- | --- |
| 空调 | 原生 Wi-Fi 集成，或红外遥控 | 原生集成可回传温度/模式；红外通常只能发命令，不能确认实际状态 |
| 电视 | Android TV / Google Cast / HDMI-CEC，或红外 | HA 里通常是 `media_player` 实体 |
| 冰箱 | 原生 Wi-Fi 集成，或只监测功率的智能插座 | 不建议用智能插座直接断电；压缩机启动电流大 |
| 洗衣机 | 原生 Wi-Fi 集成，或只监测功率的智能插座 | 不建议中途断电；功率曲线可用来判断洗涤状态 |
| 灯/开关 | Zigbee、Matter、Wi-Fi | 优先 Zigbee/Matter，本地控制更稳定 |
| 温湿度/人体/门磁 | Zigbee 传感器，或 ESPHome 自制 | ESPHome 适合自定义节点，Zigbee 适合成品传感器 |
| 空气质量/CO2/PM2.5 | Zigbee/Wi-Fi 传感器，或 ESPHome | 注意校准和预热时间 |

## 3. 各类接入方式的条件

### 3.1 原生 Wi-Fi 集成

需要：

- 设备支持 Wi-Fi，且 HA 有对应集成。
- 设备和 HA 在同一局域网，或能通过本地网络访问。
- 部分品牌需要账号登录和云端令牌。

优点：状态回传完整，控制功能多。

缺点：部分品牌只走云，断网不能用；固件升级可能改变接口。

常见品牌：美的、格力、海尔、海信、小米、Aqara、涂鸦等。购买前先查 HA 集成页面和型号支持列表。

### 3.2 Matter / Thread / Zigbee

需要：

- 设备支持对应协议。
- Zigbee 需要 Zigbee 协调器（例如 HA SkyConnect、ZBT-1、Sonoff ZBDongle）。
- Thread 需要 Thread 边界路由器（例如 HA SkyConnect、HomePod mini、Google Nest Hub）。
- Matter 设备需要 HA 支持 Matter，并与边界路由器配网。

优点：本地控制、低功耗、生态通用。

缺点：需要额外协调器/边界路由器；不同品牌兼容性仍需确认。

### 3.3 红外/射频遥控

需要：

- 红外遥控器（Broadlink RM4、小米万能遥控等）或 HA 支持的红外发射器。
- 空调/电视遥控器代码库，或自己学习按键。
- 遥控器与设备之间没有遮挡。

优点：旧家电也能接入，成本低。

缺点：大多数情况没有状态回传；空调实际温度/模式可能与 HA 显示不一致；需要维护代码库。

### 3.4 智能插座/继电器

需要：

- 额定功率、电流和负载类型匹配。
- 对于冰箱、洗衣机等感性/容性负载，必须选择支持电机/压缩机负载的产品。
- 最好带功率计量，便于做状态推断。

优点：可让非智能设备至少有开关和功率数据。

缺点：直接断电有安全风险；不能替代设备原生控制；洗衣机程序可能被打断。

**建议**：冰箱和洗衣机优先用原生集成；没有原生集成时，智能插座只做功率监测，不做自动断电。

### 3.5 云集成

需要：

- 设备品牌支持 HA 云集成。
- 账号、密码或 OAuth 授权。
- 网络能访问厂商云。

优点：配置简单，功能全。

缺点：断网不可用；隐私和稳定性依赖厂商；不建议作为唯一控制路径。

## 4. 买之前的检查清单

1. 查 HA 官方集成列表，确认品牌和具体型号。
2. 搜索该型号在 HA 社区的实际可用性，尤其是中国大陆版本。
3. 确认设备是 Wi-Fi、Zigbee、Thread、Matter 还是仅红外。
4. 确认是否需要云端账号，断网后是否还能本地控制。
5. 确认设备固件版本是否被集成支持。
6. 确认家里路由器是否支持 2.4GHz，是否有 AP 隔离/访客网络限制。
7. 确认是否需要协调器、边界路由器、红外发射器或智能插座。
8. 确认设备功率和插座/继电器额定负载。

## 5. 接入 Arvuno 的步骤

HA 侧：

1. 在 HA 添加设备集成。
2. 确认实体出现在 **开发者工具 -> 状态**。
3. 给实体分配区域，重命名为稳定 ID。

Arvuno 侧：

1. 把实体 ID 加入 `.env` 的 `ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS`。
2. 重启后端。
3. 用 `.\scripts\ha-discover.ps1 -Filter <关键词>` 核对实体。
4. 打开控制台 **设备** 页面，确认投影、在线状态和观测。
5. 只读传感器确认 Observation 和 State Estimate；执行器先在 HA 测试，再在 Arvuno 测试。

示例 allowlist：

```text
ARVUNO_HOME_ASSISTANT_ALLOWED_ENTITY_IDS=[
  "sensor.living_room_temperature",
  "sensor.living_room_humidity",
  "binary_sensor.living_room_motion",
  "binary_sensor.living_room_door",
  "climate.living_room_ac",
  "media_player.living_room_tv",
  "sensor.fridge_power",
  "sensor.washing_machine_power"
]
```

注意：Arvuno 的 HA Adapter 目前按实体逐个读取，不会导入 HA 全量实体。allowlist 越长，启动和轮询请求越多；只放你真正要观察或控制的实体。

## 6. Arvuno 能看到/控制什么

| HA 实体域 | Arvuno 设备类型 | 典型用途 |
| --- | --- | --- |
| `sensor` | 温度/湿度/其他传感器 | 只读观测 |
| `binary_sensor` | 人体/门磁 | 只读观测 |
| `light` | 灯 | 开关、亮度 |
| `switch` | 开关/插座 | 开关 |
| `climate` | 空调 | 开关、设定温度 |
| `media_player` | 电视/音箱 | 开关 |
| 其他域 | `unknown` | 只读或不可用 |

当前 Arvuno 的 Observation 属性字典主要覆盖温度、湿度、光照、CO2、人体、门磁和设备可用性。功率、电量、电流、电压等传感器实体可以进入设备投影，但暂不会生成对应的状态估计；如果后续要做冰箱/洗衣机的功率分析，需要扩展属性字典和归一化规则。

Arvuno 当前 HA Adapter 的写操作默认关闭。要测试空调/电视/灯：

1. 仅在 development 环境设置 `ARVUNO_HOME_ASSISTANT_WRITE_ENABLED=true`。
2. 重启后端。
3. 确认实体在 allowlist 内，并且设备类型支持对应动作。
4. 通过工具执行链发起动作，按提示完成一次性确认。
5. 测试完改回 `false`。

生产环境会直接拒绝 `ARVUNO_HOME_ASSISTANT_WRITE_ENABLED=true`。

## 7. 安全边界

1. 不把 HA 或 Arvuno 直接暴露到公网。
2. 智能家电放在独立 IoT Wi-Fi/VLAN，避免和主网络互相扫描。
3. 冰箱、洗衣机等大功率设备不要用普通智能插座做自动断电。
4. 不接入门锁、燃气、医疗设备等高风险设备。
5. 云账号和令牌只放在 HA 或受保护的 `.env`，不要提交到 Git。
6. 红外方案的状态不是真实反馈，Arvuno 不能把它当作已验证状态。

## 8. 推荐的第一批家电接入顺序

1. 灯/开关：验证 Arvuno 的开关控制和状态回读。
2. 空调：验证 `climate` 实体和设定温度。
3. 电视：验证 `media_player` 实体和开关。
4. 冰箱/洗衣机：优先只读功率监测，不做自动断电。
5. 更多传感器：按房间逐步加，不要一次性把全屋实体塞进 allowlist。
