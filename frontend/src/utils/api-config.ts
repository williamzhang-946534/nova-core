const tokenStorageKey = "arvuno.api-token";
const baseUrlStorageKey = "arvuno.api-base-url";
const configuredBaseUrl = import.meta.env.VITE_API_BASE_URL || "http://127.0.0.1:8000";

function isLoopbackHostname(hostname: string): boolean {
  const normalized = hostname
    .trim()
    .toLowerCase()
    .replace(/^\[|\]$/g, "");
  return (
    normalized === "localhost" ||
    normalized === "127.0.0.1" ||
    normalized === "::1" ||
    normalized === "0.0.0.0"
  );
}

function resolveDefaultBaseUrl(): string {
  const location = globalThis.window?.location;
  if (location && !isLoopbackHostname(location.hostname)) {
    return `${location.protocol}//${location.host}`;
  }
  return configuredBaseUrl;
}

const defaultBaseUrl = resolveDefaultBaseUrl();

export function getApiToken(): string {
  return globalThis.localStorage?.getItem(tokenStorageKey) ?? "";
}

export function setApiToken(token: string): void {
  if (token.trim().length === 0) {
    globalThis.localStorage?.removeItem(tokenStorageKey);
  } else {
    globalThis.localStorage?.setItem(tokenStorageKey, token.trim());
  }
}

export function getApiBaseUrl(): string {
  return globalThis.localStorage?.getItem(baseUrlStorageKey) ?? defaultBaseUrl;
}

export function setApiBaseUrl(url: string): void {
  const normalized = url.trim().replace(/\/$/, "");
  if (normalized.length === 0 || normalized === defaultBaseUrl.replace(/\/$/, "")) {
    globalThis.localStorage?.removeItem(baseUrlStorageKey);
  } else {
    globalThis.localStorage?.setItem(baseUrlStorageKey, normalized);
  }
}

export function hasStoredApiToken(): boolean {
  return getApiToken().length > 0;
}
