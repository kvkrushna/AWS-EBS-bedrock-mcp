import { config } from "../common/config";
import { getEbsCredentials } from "../common/secrets";
import { logger } from "../common/logger";
import { mockEbsGet, mockEbsPost } from "./mock";

/**
 * REST client for Oracle EBS Integrated SOA Gateway (ISG).
 *
 * ISG exposes services under a context path (default `/webservices/rest`) as:
 *     <baseUrl><context>/<serviceAlias>/<method>/
 * Auth is HTTP Basic with the EBS service account, and ISG requires the
 * `REST-Framework-Version` header.
 *
 * EBS is external to the VPC: these calls egress over the internet via the NAT
 * gateway, so the NAT Elastic IP is what the ISG firewall must allow-list.
 *
 * Service aliases/methods are deployment-specific — set them in the tool files.
 */
export class EbsClient {
  private readonly base: string;

  constructor(baseUrl: string, restContext: string) {
    // Normalise into a single base ending in "/" so URL resolution appends cleanly.
    const root = baseUrl.replace(/\/+$/, "");
    const ctx = "/" + restContext.replace(/^\/+|\/+$/g, "");
    this.base = `${root}${ctx}/`;
  }

  private async headers(): Promise<Record<string, string>> {
    const { username, password } = await getEbsCredentials();
    return {
      Authorization: "Basic " + Buffer.from(`${username}:${password}`).toString("base64"),
      "REST-Framework-Version": "1",
      Accept: "application/json",
    };
  }

  private url(servicePath: string, query: Record<string, string | number | undefined>): URL {
    const url = new URL(servicePath.replace(/^\/+/, ""), this.base);
    for (const [k, v] of Object.entries(query)) {
      if (v !== undefined && v !== "") url.searchParams.set(k, String(v));
    }
    return url;
  }

  private async send<T>(url: URL, init: RequestInit, correlationId?: string): Promise<T> {
    const started = Date.now();
    const res = await fetch(url, { ...init, headers: { ...(await this.headers()), ...init.headers } });
    logger.info("ebs_request", {
      correlationId,
      method: init.method ?? "GET",
      path: url.pathname,
      status: res.status,
      ms: Date.now() - started,
    });
    if (!res.ok) {
      const body = await res.text().catch(() => "");
      throw new Error(`EBS ISG request failed (${res.status}): ${body.slice(0, 500)}`);
    }
    return (await res.json()) as T;
  }

  /** GET an ISG service (for query services deployed as GET). */
  async get<T = unknown>(
    servicePath: string,
    query: Record<string, string | number | undefined> = {},
    correlationId?: string,
  ): Promise<T> {
    if (config.ebsMock) {
      logger.info("ebs_request", { correlationId, method: "GET", path: servicePath, status: 200, ms: 0, mock: true });
      return mockEbsGet(servicePath, query) as T;
    }
    return this.send<T>(this.url(servicePath, query), { method: "GET" }, correlationId);
  }

  /** POST to an ISG service (for PL/SQL APIs deployed as POST with a JSON body). */
  async post<T = unknown>(
    servicePath: string,
    body: unknown,
    correlationId?: string,
  ): Promise<T> {
    if (config.ebsMock) {
      logger.info("ebs_request", { correlationId, method: "POST", path: servicePath, status: 200, ms: 0, mock: true });
      return mockEbsPost(servicePath, body) as T;
    }
    return this.send<T>(
      this.url(servicePath, {}),
      { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) },
      correlationId,
    );
  }
}

export const ebsClient = new EbsClient(config.ebsBaseUrl, config.ebsRestContext);
