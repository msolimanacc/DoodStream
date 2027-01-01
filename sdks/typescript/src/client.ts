import { AccountService } from "./application/account-service.js";
import { ExtrasService } from "./application/extras-service.js";
import { FileService } from "./application/files-service.js";
import { FolderService } from "./application/folders-service.js";
import { RemoteUploadService } from "./application/remote-upload-service.js";
import { UploadService } from "./application/upload-service.js";
import {
  type DoodStreamConfig,
  ResolvedDoodStreamConfig,
} from "./domain/config.js";
import { REDACTED_MARKER } from "./domain/errors.js";
import type { HttpTransport } from "./domain/ports.js";
import { FetchHttpTransport } from "./infrastructure/http-transport.js";
import { RetryingHttpTransport } from "./infrastructure/retry-transport.js";

/**
 * Composition root for the DoodStream TypeScript SDK.
 *
 * Uses pure Web/WinterCG APIs (`fetch`, `URL`, `FormData`, `AbortController`, `setTimeout`)
 * so it runs unmodified on Node.js 24/26+, React Native 0.89 / Expo SDK 58, and modern browsers.
 */
export class DoodStreamClient {
  readonly account: AccountService;
  readonly upload: UploadService;
  readonly remoteUpload: RemoteUploadService;
  readonly folders: FolderService;
  readonly files: FileService;
  readonly extras: ExtrasService;

  readonly #config: ResolvedDoodStreamConfig;

  constructor(config: DoodStreamConfig, transport?: HttpTransport) {
    this.#config = new ResolvedDoodStreamConfig(config);
    const baseTransport = transport ?? new FetchHttpTransport(this.#config);
    const effectiveTransport = new RetryingHttpTransport(
      baseTransport,
      this.#config.retryPolicy,
      this.#config.sleeper,
      this.#config.random,
      this.#config.rateLimiter,
    );

    this.account = new AccountService(effectiveTransport, this.#config.apiKey);
    this.upload = new UploadService(effectiveTransport, this.#config.apiKey);
    this.remoteUpload = new RemoteUploadService(effectiveTransport, this.#config.apiKey);
    this.folders = new FolderService(effectiveTransport, this.#config.apiKey);
    this.files = new FileService(effectiveTransport, this.#config.apiKey);
    this.extras = new ExtrasService(this.#config.embedBaseUrl);
  }

  toJSON(): Record<string, unknown> {
    return {
      apiKey: REDACTED_MARKER,
      baseUrl: this.#config.baseUrl,
      embedBaseUrl: this.#config.embedBaseUrl,
      timeoutMs: this.#config.timeoutMs,
      uploadTimeoutMs: this.#config.uploadTimeoutMs,
    };
  }

  toString(): string {
    return `DoodStreamClient { baseUrl: "${this.#config.baseUrl}", embedBaseUrl: "${this.#config.embedBaseUrl}", apiKey: "${REDACTED_MARKER}" }`;
  }

  [Symbol.for("nodejs.util.inspect.custom")](): string {
    return this.toString();
  }
}
