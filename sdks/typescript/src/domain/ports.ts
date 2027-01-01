export interface HttpResponse {
  readonly statusCode: number;
  readonly body: string;
  readonly retryAfterMs?: number;
  readonly contentType?: string;
}

export type MultipartFilePart =
  | {
      readonly kind: "blob";
      readonly blob: Blob;
      readonly filename: string;
    }
  | {
      readonly kind: "bytes";
      readonly bytes: Uint8Array;
      readonly filename: string;
      readonly contentType?: string;
    }
  | {
      readonly kind: "stream";
      readonly stream: ReadableStream<Uint8Array>;
      readonly filename: string;
      readonly contentType?: string;
    }
  | {
      readonly kind: "stream-factory";
      readonly getStream: () => ReadableStream<Uint8Array>;
      readonly filename: string;
      readonly contentType?: string;
    };

export interface MultipartUploadRequest {
  readonly absoluteUrl: string;
  readonly fields: Readonly<Record<string, string>>;
  readonly filePart?: MultipartFilePart;
  readonly prebuiltFormData?: FormData;
  readonly isReplayable: boolean;
  readonly signal?: AbortSignal;
}

export interface HttpTransport {
  get(
    path: string,
    query: Readonly<Record<string, string | undefined>>,
    isIdempotent: boolean,
    signal?: AbortSignal,
  ): Promise<HttpResponse>;
  postMultipart(request: MultipartUploadRequest): Promise<HttpResponse>;
}
