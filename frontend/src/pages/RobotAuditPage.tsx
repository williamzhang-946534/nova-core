import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { Alert, Button, Card, Descriptions, Empty, Select, Space, Table, Tag } from "antd";
import type { ColumnsType } from "antd/es/table";
import { ReloadOutlined } from "@ant-design/icons";

import ApiErrorAlert from "@/components/ApiErrorAlert";
import PageLoading from "@/components/PageLoading";
import {
  getRuntimeStatus,
  listCapabilities,
  listConsents,
  listRobotEvents,
  listRobotTaskRequests,
  listRobots,
} from "@/api/robots";
import type { RobotConsent, RobotEvent, RobotTaskRequest } from "@/types/robots";
import { formatDateTime, formatJson } from "@/utils/format";

const statusColor = (value: string) => {
  if (["online", "idle", "succeeded", "granted", "connected"].includes(value)) return "green";
  if (
    [
      "busy",
      "running",
      "awaiting_confirmation",
      "cancel_requested",
      "stopping",
      "execution_state_unknown",
    ].includes(value)
  ) {
    return "gold";
  }
  if (
    ["error", "offline", "failed", "revoked", "expired", "timeout", "cancel_failed"].includes(value)
  ) {
    return "red";
  }
  if (["emergency_stopped", "critical", "unavailable"].includes(value)) return "volcano";
  return "default";
};

const StatusTag = ({ value }: { value: string }) => (
  <Tag color={statusColor(value)}>{value.replace(/_/g, " ")}</Tag>
);

export default function RobotAuditPage() {
  const [selectedRobotId, setSelectedRobotId] = useState<string>();
  const robotsQuery = useQuery({ queryKey: ["robots"], queryFn: () => listRobots() });
  const robotId = selectedRobotId ?? robotsQuery.data?.[0]?.id;

  const runtimeQuery = useQuery({
    queryKey: ["robot-runtime", robotId],
    queryFn: () => getRuntimeStatus(robotId ?? ""),
    enabled: Boolean(robotId),
  });
  const capabilitiesQuery = useQuery({
    queryKey: ["robot-capabilities", robotId],
    queryFn: () => listCapabilities(robotId ?? ""),
    enabled: Boolean(robotId),
  });
  const consentsQuery = useQuery({
    queryKey: ["robot-consents", robotId],
    queryFn: () => listConsents(robotId ?? ""),
    enabled: Boolean(robotId),
  });
  const taskRequestsQuery = useQuery({
    queryKey: ["robot-task-requests", robotId],
    queryFn: () => listRobotTaskRequests(robotId ?? ""),
    enabled: Boolean(robotId),
  });
  const eventsQuery = useQuery({
    queryKey: ["robot-events", robotId],
    queryFn: () => listRobotEvents(robotId ?? ""),
    enabled: Boolean(robotId),
  });

  if (robotsQuery.isPending) {
    return <PageLoading text="正在读取机器人审计数据..." />;
  }

  if (robotsQuery.isError) {
    return <ApiErrorAlert error={robotsQuery.error} onRetry={() => void robotsQuery.refetch()} />;
  }

  const runtime = runtimeQuery.data;
  const capabilities = capabilitiesQuery.data ?? [];
  const consents = consentsQuery.data ?? [];
  const tasks = taskRequestsQuery.data ?? [];
  const events = eventsQuery.data ?? [];
  const safetyEvents = events.filter((event) => event.event_type === "safety_changed");

  const capabilityColumns: ColumnsType<(typeof capabilities)[number]> = [
    { title: "能力", dataIndex: "capability", render: (value: string) => value.replace(/_/g, " ") },
    {
      title: "生命周期",
      key: "lifecycle",
      render: (_, capability) => (
        <Space size={4} wrap>
          {capability.discovered ? <Tag color="blue">discovered</Tag> : null}
          {capability.supported ? <Tag color="cyan">supported</Tag> : <Tag>unsupported</Tag>}
          {capability.enabled ? <Tag color="green">enabled</Tag> : <Tag>disabled</Tag>}
          {capability.approved ? <Tag color="green">approved</Tag> : <Tag>unapproved</Tag>}
          {capability.consent_granted ? <Tag color="green">consented</Tag> : null}
        </Space>
      ),
    },
    {
      title: "风险",
      dataIndex: "risk_level",
      render: (value: string) => <StatusTag value={value} />,
    },
    {
      title: "可执行",
      dataIndex: "executable",
      render: (value: boolean) =>
        value ? <Tag color="green">yes</Tag> : <Tag color="orange">blocked</Tag>,
    },
  ];

  const consentColumns: ColumnsType<RobotConsent> = [
    { title: "能力", dataIndex: "capability", render: (value: string) => value.replace(/_/g, " ") },
    {
      title: "数据类别",
      dataIndex: "data_category",
      render: (value: string) => <Tag>{value}</Tag>,
    },
    {
      title: "空间",
      dataIndex: "space_id",
      render: (value: string | null) => <span className="mono-text">{value ?? "所有空间"}</span>,
    },
    { title: "状态", dataIndex: "status", render: (value: string) => <StatusTag value={value} /> },
    { title: "授权来源", dataIndex: "grant_source", responsive: ["md"] as never },
    {
      title: "授权时间",
      dataIndex: "granted_at",
      render: formatDateTime,
      responsive: ["md"] as never,
    },
    {
      title: "到期时间",
      dataIndex: "expires_at",
      render: formatDateTime,
      responsive: ["md"] as never,
    },
  ];

  const taskColumns: ColumnsType<RobotTaskRequest> = [
    {
      title: "请求 ID",
      dataIndex: "id",
      render: (value: string) => <span className="mono-text">{value}</span>,
    },
    { title: "动作", dataIndex: "capability", render: (value: string) => value.replace(/_/g, " ") },
    { title: "状态", dataIndex: "status", render: (value: string) => <StatusTag value={value} /> },
    {
      title: "结果 / 错误",
      key: "outcome",
      render: (_, task) => {
        const value = task.result ?? task.error;
        return <span className="mono-text secondary-text">{value ? formatJson(value) : "-"}</span>;
      },
    },
    {
      title: "执行关联",
      key: "correlation",
      render: (_, task) => (
        <Space size={4} wrap>
          <span className="mono-text">{task.task_id ?? "-"}</span>
          <span className="mono-text secondary-text">{task.tool_execution_id ?? "-"}</span>
        </Space>
      ),
    },
    { title: "完成时间", dataIndex: "completed_at", render: formatDateTime },
  ];

  const eventColumns: ColumnsType<RobotEvent> = [
    {
      title: "事件",
      dataIndex: "event_type",
      render: (value: string) => <StatusTag value={value} />,
    },
    {
      title: "级别",
      dataIndex: "severity",
      render: (value: string) => <StatusTag value={value} />,
    },
    {
      title: "迟到",
      dataIndex: "late_arrival",
      render: (value: boolean) => (value ? <Tag color="orange">late</Tag> : "-"),
    },
    {
      title: "详情",
      dataIndex: "payload",
      render: (value: Record<string, unknown>) => (
        <span className="mono-text secondary-text">{formatJson(value)}</span>
      ),
    },
    { title: "发生时间", dataIndex: "occurred_at", render: formatDateTime },
  ];

  return (
    <section className="page-stack">
      <header className="page-header">
        <div>
          <h1>机器人审计</h1>
          <p>只读查看机器人状态、能力、任务、安全事件和授权结果。</p>
        </div>
        <Space wrap>
          <Select
            value={robotId}
            onChange={setSelectedRobotId}
            loading={robotsQuery.isFetching}
            className="fixed-select"
            options={robotsQuery.data.map((item) => ({ value: item.id, label: item.name }))}
          />
          <Button icon={<ReloadOutlined />} onClick={() => void robotsQuery.refetch()}>
            刷新
          </Button>
        </Space>
      </header>

      {runtimeQuery.isError ? <ApiErrorAlert error={runtimeQuery.error} /> : null}
      {capabilitiesQuery.isError ? <ApiErrorAlert error={capabilitiesQuery.error} /> : null}
      {consentsQuery.isError ? <ApiErrorAlert error={consentsQuery.error} /> : null}
      {taskRequestsQuery.isError ? <ApiErrorAlert error={taskRequestsQuery.error} /> : null}
      {eventsQuery.isError ? <ApiErrorAlert error={eventsQuery.error} /> : null}

      {!robotId ? (
        <Card>
          <Empty description="暂无注册机器人" />
        </Card>
      ) : (
        <>
          <Card title="状态与安全">
            {runtime ? (
              <Descriptions bordered size="small" column={{ xs: 1, md: 3 }}>
                <Descriptions.Item label="运行状态">
                  <StatusTag value={runtime.state} />
                </Descriptions.Item>
                <Descriptions.Item label="连接">{runtime.connection_state}</Descriptions.Item>
                <Descriptions.Item label="状态新鲜度">
                  <Tag color={runtime.is_fresh ? "green" : "orange"}>
                    {runtime.is_fresh ? "fresh" : "stale"}
                  </Tag>
                </Descriptions.Item>
                <Descriptions.Item label="运动安全">
                  <StatusTag value={runtime.motion_safety_state} />
                </Descriptions.Item>
                <Descriptions.Item label="安全事件">
                  <Tag color={safetyEvents.length > 0 ? "volcano" : "green"}>
                    {safetyEvents.length}
                  </Tag>
                </Descriptions.Item>
                <Descriptions.Item label="故障代码">
                  <span className="mono-text">{runtime.error_code ?? "-"}</span>
                </Descriptions.Item>
                <Descriptions.Item label="最后活动">
                  {formatDateTime(runtime.last_seen_at)}
                </Descriptions.Item>
                <Descriptions.Item label="活动任务">{runtime.active_task_count}</Descriptions.Item>
                <Descriptions.Item label="评估时间">
                  {formatDateTime(runtime.last_evaluated_at)}
                </Descriptions.Item>
              </Descriptions>
            ) : (
              <Empty description="暂无运行状态" />
            )}
          </Card>

          {runtime?.state === "stale" || runtime?.state === "offline" ? (
            <Alert type="warning" showIcon message="审计数据不是实时状态" />
          ) : null}
          {runtime?.error_code ? (
            <Alert type="error" showIcon message="机器人故障" description={runtime.error_code} />
          ) : null}

          <Card title={`能力审计（${capabilities.length}）`}>
            <Table
              rowKey="capability"
              columns={capabilityColumns}
              dataSource={capabilities}
              loading={capabilitiesQuery.isFetching}
              size="small"
              pagination={false}
              locale={{ emptyText: <Empty description="暂无能力记录" /> }}
            />
          </Card>

          <Card title={`动作与执行结果（${tasks.length}）`}>
            <Table
              rowKey="id"
              columns={taskColumns}
              dataSource={tasks}
              loading={taskRequestsQuery.isFetching}
              size="small"
              pagination={{ pageSize: 8, hideOnSinglePage: true }}
              locale={{ emptyText: <Empty description="暂无机器人动作" /> }}
            />
          </Card>

          <Card title={`安全与状态事件（${events.length}）`}>
            <Table
              rowKey="id"
              columns={eventColumns}
              dataSource={events}
              loading={eventsQuery.isFetching}
              size="small"
              pagination={{ pageSize: 8, hideOnSinglePage: true }}
              locale={{ emptyText: <Empty description="暂无机器人事件" /> }}
            />
          </Card>

          <Card title={`授权审计（${consents.length}）`}>
            <Table
              rowKey="id"
              columns={consentColumns}
              dataSource={consents}
              loading={consentsQuery.isFetching}
              size="small"
              pagination={{ pageSize: 8, hideOnSinglePage: true }}
              locale={{ emptyText: <Empty description="暂无授权记录" /> }}
            />
          </Card>
        </>
      )}
    </section>
  );
}
