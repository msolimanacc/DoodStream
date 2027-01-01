package io.github.msolimanacc.doodstream.domain;

import java.util.Map;

/**
 * Transport port abstracting HTTP GET and streaming multipart POST requests.
 */
public interface HttpTransport extends AutoCloseable {

    HttpResponse get(String path, Map<String, String> query, boolean idempotent);

    HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart);

    @Override
    default void close() {
        // Default no-op for caller-supplied transports.
    }
}
