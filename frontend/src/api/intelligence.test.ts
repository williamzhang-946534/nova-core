import { afterEach, expect, test, vi } from "vitest";

import { createGoal } from "./intelligence";

vi.mock("@/utils/api-config", () => ({
  getApiBaseUrl: () => "http://127.0.0.1:8000",
  getApiToken: () => "test-token",
}));

const fetchMock = vi.fn();

vi.stubGlobal("fetch", fetchMock);

afterEach(() => {
  fetchMock.mockReset();
});

test("creates a goal with an explicit authorization scope", async () => {
  const goal = {
    id: "goal-1",
    environment_id: "env-1",
    title: "Turn on light",
    description: null,
    objective: "Turn on light",
    origin_type: "user",
    origin_record_id: null,
    status: "candidate",
    goal_type: "device_state",
    scope: {},
    desired_state: {},
    constraints: {},
    prohibitions: [],
    clarifications: [],
    unknowns: [],
    success_conditions: [],
    failure_conditions: [],
    priority: "normal",
    authorization_scope: { max_risk_level: "low_risk" },
    time_window: null,
    reasoning_session_id: null,
    parent_goal_id: null,
    confirmed_by_user: false,
    created_at: "2026-11-17T00:00:00Z",
    updated_at: "2026-11-17T00:00:00Z",
    closed_at: null,
  };
  fetchMock.mockResolvedValue(
    new Response(JSON.stringify({ data: goal }), {
      status: 201,
      headers: { "Content-Type": "application/json" },
    }),
  );

  await expect(
    createGoal({ objective: "Turn on light", maxRiskLevel: "low_risk" }),
  ).resolves.toMatchObject({ id: "goal-1" });
  const init = fetchMock.mock.calls[0]?.[1] as RequestInit;
  expect(JSON.parse(String(init.body))).toMatchObject({
    authorization_scope: {
      max_risk_level: "low_risk",
      automatic_execution: "none",
      device_scope: "requested_target_only",
    },
  });
});
