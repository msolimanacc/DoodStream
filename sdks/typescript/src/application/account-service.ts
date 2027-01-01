import type {
  AccountInfo,
  AccountStat,
  AccountStatsOptions,
  DmcaItem,
  DmcaListOptions,
  RequestOptions,
} from "../domain/models.js";
import type { HttpTransport } from "../domain/ports.js";
import { parseAccountInfo, parseAccountStats, parseDmcaList } from "../infrastructure/parsers.js";
import { requireIsoDate, requirePositiveInt } from "./validation.js";

/**
 * Service for DoodStream account information, daily reports, and DMCA listings.
 */
export class AccountService {
  private readonly transport: HttpTransport;
  readonly #apiKey: string;

  constructor(transport: HttpTransport, apiKey: string) {
    this.transport = transport;
    this.#apiKey = apiKey;
  }

  /**
   * Retrieves account metadata via `GET /account/info`.
   */
  async getInfo(options?: RequestOptions): Promise<AccountInfo> {
    const response = await this.transport.get("/account/info", {}, true, options?.signal);
    return parseAccountInfo(response, this.#apiKey);
  }

  /**
   * Retrieves daily account statistics via `GET /account/stats`.
   */
  async getStats(options?: AccountStatsOptions): Promise<AccountStat[]> {
    const query: Record<string, string | undefined> = {};
    if (options?.last !== undefined) {
      query.last = String(requirePositiveInt(options.last, "last"));
    }
    if (options?.fromDate !== undefined) {
      query.from_date = requireIsoDate(options.fromDate, "fromDate");
    }
    if (options?.toDate !== undefined) {
      query.to_date = requireIsoDate(options.toDate, "toDate");
    }

    const response = await this.transport.get("/account/stats", query, true, options?.signal);
    return parseAccountStats(response, this.#apiKey);
  }

  /**
   * Retrieves DMCA-reported files via `GET /dmca/list`.
   */
  async getDmcaList(options?: DmcaListOptions): Promise<DmcaItem[]> {
    const query: Record<string, string | undefined> = {};
    if (options?.perPage !== undefined) {
      query.per_page = String(requirePositiveInt(options.perPage, "perPage"));
    }
    if (options?.page !== undefined) {
      query.page = String(requirePositiveInt(options.page, "page"));
    }

    const response = await this.transport.get("/dmca/list", query, true, options?.signal);
    return parseDmcaList(response, this.#apiKey);
  }
}
