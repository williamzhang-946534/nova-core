import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { renderToStaticMarkup } from "react-dom/server";
import { expect, test, vi } from "vitest";

import type { MultimodalConsent, MultimodalDataAccessGrant } from "@/types/governance";

const pending = vi.hoisted(() => () => new Promise<never>(() => {}));

import MultimodalPage from "./MultimodalPage";

vi.mock("@/api/governance", () => ({
  createMultimodalConsent: pending,
  createMultimodalGrant: pending,
  getMultimodalCapabilities: pending,
  listMultimodalAuditEvents: pending,
  listMultimodalConsents: pending,
  listMultimodalExtractions: pending,
  listMultimodalGrants: pending,
  listMultimodalProviders: pending,
  purgeMultimodalAsset: pending,
  revokeMultimodalConsent: pending,
  revokeMultimodalGrant: pending,
}));

const consent: MultimodalConsent = {
  id: "consent-1",
  environment_id: "environment-1",
  user_id: "user-1",
  consent_type: "processing",
  modality: "audio",
  purpose: "speech_input",
  provider_name: null,
  processing_locations: ["local"],
  space_ids: [],
  granted_at: "2026-11-17T00:00:00Z",
  expires_at: null,
  revoked_at: null,
  status: "granted",
  scope: {},
  evidence: null,
};

const grant: MultimodalDataAccessGrant = {
  id: "grant-1",
  environment_id: "environment-1",
  user_id: "user-1",
  modalities: ["audio"],
  space_ids: ["space-1"],
  granted_at: "2026-11-17T00:00:00Z",
  expires_at: null,
  revoked_at: null,
  status: "granted",
  scope: {},
  evidence: null,
};

function renderWithRecords(
  records: {
    consents: MultimodalConsent[];
    grants: MultimodalDataAccessGrant[];
  },
  defaultActiveTab: "consents" | "grants",
) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  queryClient.setQueryData(["multimodal-capabilities"], {
    camera_capture_enabled: false,
    microphone_capture_enabled: false,
    continuous_video_analysis_enabled: false,
    cloud_processing_enabled: false,
  });
  queryClient.setQueryData(["multimodal-consents", ""], records.consents);
  queryClient.setQueryData(["multimodal-grants", ""], records.grants);

  return renderToStaticMarkup(
    <QueryClientProvider client={queryClient}>
      <MultimodalPage defaultActiveTab={defaultActiveTab} />
    </QueryClientProvider>,
  );
}

test("MultimodalPage shows revoke actions only for granted records", () => {
  const consentHtml = renderWithRecords({ consents: [consent], grants: [grant] }, "consents");
  const grantHtml = renderWithRecords({ consents: [consent], grants: [grant] }, "grants");

  expect(consentHtml).toContain("granted");
  expect((consentHtml.match(/撤 销/g) ?? []).length).toBe(1);
  expect(grantHtml).toContain("granted");
  expect((grantHtml.match(/撤 销/g) ?? []).length).toBe(1);
});

test("MultimodalPage hides revoke actions after revocation", () => {
  const records: {
    consents: MultimodalConsent[];
    grants: MultimodalDataAccessGrant[];
  } = {
    consents: [{ ...consent, status: "revoked", revoked_at: "2026-11-17T01:00:00Z" }],
    grants: [{ ...grant, status: "revoked", revoked_at: "2026-11-17T01:00:00Z" }],
  };
  const consentHtml = renderWithRecords(records, "consents");
  const grantHtml = renderWithRecords(records, "grants");

  expect(consentHtml).toContain("revoked");
  expect(consentHtml).not.toContain("撤 销");
  expect(grantHtml).toContain("revoked");
  expect(grantHtml).not.toContain("撤 销");
});
