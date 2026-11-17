import { afterEach, expect, test, vi } from "vitest";

import { getHistoryTrends } from "./history";

vi.mock("@/utils/api-config", () => ({
  getApiBaseUrl: () => "http://127.0.0.1:8000",
  getApiToken: () => "test-token",
}));

const fetchMock = vi.fn();

vi.stubGlobal("fetch", fetchMock);

afterEach(() => {
  fetchMock.mockReset();
});

test("accepts a trend response without time-range records", async () => {
  const trend = {
    range: {
      start_time: "2026-11-16T00:00:00Z",
      end_time: "2026-11-17T00:00:00Z",
      local_start_time: "2026-11-16T08:00:00+08:00",
      local_end_time: "2026-11-17T08:00:00+08:00",
    },
    time_semantics: {
      storage_timezone: "UTC",
      local_timezone: "Asia/Shanghai",
      query_time_basis: "received_at",
      collected_time_available: 0,
      received_time_available: 0,
      processed_time_available: 0,
      late_arrival_threshold_seconds: 60,
      clock_skew_tolerance_seconds: 30,
      late_observations: [],
      future_clock_skew_observations: [],
      observations_without_collected_time: [],
    },
    attribute: "temperature",
    group_by: "space",
    include_descendants: true,
    statistics: [],
    missing_ranges: [],
    warnings: [],
    generated_at: "2026-11-17T00:00:00Z",
  };
  fetchMock.mockResolvedValue(
    new Response(JSON.stringify({ data: trend }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    }),
  );

  await expect(
    getHistoryTrends({
      startTime: "2026-11-16T00:00:00Z",
      endTime: "2026-11-17T00:00:00Z",
      attribute: "temperature",
      groupBy: "space",
      includeDescendants: true,
      limit: 100,
    }),
  ).resolves.toMatchObject({ attribute: "temperature", statistics: [] });
  expect(fetchMock.mock.calls[0]?.[0]).toContain("/api/history/trends");
});
