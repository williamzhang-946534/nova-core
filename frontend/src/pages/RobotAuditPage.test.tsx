import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { renderToStaticMarkup } from "react-dom/server";
import { MemoryRouter } from "react-router-dom";
import { expect, test, vi } from "vitest";

import type {
  Robot,
  RobotCapability,
  RobotConsent,
  RobotEvent,
  RobotRuntimeStatus,
  RobotTaskRequest,
} from "@/types/robots";

const pending = vi.hoisted(() => () => new Promise<never>(() => {}));

import RobotAuditPage from "./RobotAuditPage";

vi.mock("@/api/robots", () => ({
  listRobots: pending,
  getRuntimeStatus: pending,
  listCapabilities: pending,
  listConsents: pending,
  listRobotTaskRequests: pending,
  listRobotEvents: pending,
}));

test("RobotAuditPage renders read-only audit records", () => {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  queryClient.setQueryData(["robots"], [{ id: "robot-1", name: "Desktop Simulator" }] as Robot[]);
  queryClient.setQueryData(["robot-runtime", "robot-1"], {
    state: "idle",
    connection_state: "connected",
    motion_safety_state: "safe",
    is_fresh: true,
    error_code: null,
    active_task_count: 1,
  } as RobotRuntimeStatus);
  queryClient.setQueryData(["robot-capabilities", "robot-1"], [
    { capability: "observe_scene", executable: false, risk_level: "low" },
  ] as RobotCapability[]);
  queryClient.setQueryData(["robot-consents", "robot-1"], [
    {
      id: "consent-1",
      capability: "listen",
      data_category: "microphone",
      status: "granted",
    },
  ] as RobotConsent[]);
  queryClient.setQueryData(["robot-task-requests", "robot-1"], [
    {
      id: "request-1",
      capability: "observe_scene",
      status: "succeeded",
      task_id: "task-1",
      tool_execution_id: "execution-1",
    },
  ] as RobotTaskRequest[]);
  queryClient.setQueryData(["robot-events", "robot-1"], [
    {
      id: "robot-event-1",
      event_type: "safety_changed",
      severity: "warning",
      late_arrival: false,
    },
  ] as RobotEvent[]);
  const html = renderToStaticMarkup(
    <QueryClientProvider client={queryClient}>
      <MemoryRouter initialEntries={["/robots/audit"]}>
        <RobotAuditPage />
      </MemoryRouter>
    </QueryClientProvider>,
  );

  expect(html).toContain("机器人审计");
  expect(html).toContain("只读查看机器人状态");
  expect(html).toContain("Desktop Simulator");
  expect(html).toContain("能力审计（1）");
  expect(html).toContain("动作与执行结果（1）");
  expect(html).toContain("安全与状态事件（1）");
  expect(html).toContain("授权审计（1）");
});
