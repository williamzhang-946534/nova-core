import { afterEach, describe, expect, test, vi } from "vitest";

afterEach(() => {
  vi.unstubAllGlobals();
  vi.resetModules();
});

async function loadApiConfig(hostname: string, host = `${hostname}:5173`, protocol = "http:") {
  vi.resetModules();
  vi.stubGlobal("window", { location: { hostname, host, protocol } });
  return import("./api-config");
}

describe("api base URL selection", () => {
  test("uses the page origin for LAN hosts", async () => {
    const config = await loadApiConfig("192.168.0.104");

    expect(config.getApiBaseUrl()).toBe("http://192.168.0.104:5173");
  });

  test("keeps the configured backend for localhost", async () => {
    const config = await loadApiConfig("localhost", "localhost:5173");

    expect(config.getApiBaseUrl()).toBe("http://127.0.0.1:8000");
  });
});
