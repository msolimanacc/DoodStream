package io.github.msolimanacc.doodstream.domain;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Objects;
import java.util.function.Supplier;

/**
 * Represents a streaming multipart file part. Path and stream-factory sources are replayable on 429;
 * raw {@link InputStream} sources are non-replayable and never buffered into RAM.
 */
public record MultipartFilePart(
        String fieldName,
        String fileName,
        String contentType,
        Path filePath,
        InputStream stream,
        Supplier<InputStream> streamFactory,
        Long contentLength,
        boolean replayable
) {

    public static final String DEFAULT_FIELD_NAME = "file";
    public static final String DEFAULT_CONTENT_TYPE = "application/octet-stream";

    public MultipartFilePart {
        if (fieldName == null || fieldName.isBlank()) {
            fieldName = DEFAULT_FIELD_NAME;
        }
        if (fileName == null || fileName.isEmpty()) {
            throw new ValidationException("fileName", "fileName is required and cannot be empty.");
        }
        if (contentType == null || contentType.isBlank()) {
            contentType = DEFAULT_CONTENT_TYPE;
        }
        int sources = (filePath != null ? 1 : 0) + (stream != null ? 1 : 0) + (streamFactory != null ? 1 : 0);
        if (sources != 1) {
            throw new ValidationException("file", "Exactly one of filePath, stream, or streamFactory must be supplied.");
        }
    }

    public static MultipartFilePart fromPath(Path filePath) {
        return fromPath(filePath, DEFAULT_CONTENT_TYPE);
    }

    public static MultipartFilePart fromPath(Path filePath, String contentType) {
        Objects.requireNonNull(filePath, "filePath must not be null");
        Path namePath = filePath.getFileName();
        if (namePath == null || namePath.toString().isEmpty()) {
            throw new ValidationException("filePath", "filePath must point to a file with a valid name.");
        }
        Long size = null;
        try {
            if (Files.isRegularFile(filePath)) {
                size = Files.size(filePath);
            }
        } catch (IOException ignored) {
            // Leave contentLength null if stat fails; transport will report read error if unreadable.
        }
        return new MultipartFilePart(DEFAULT_FIELD_NAME, namePath.toString(), contentType, filePath, null, null, size, true);
    }

    public static MultipartFilePart fromStream(InputStream stream, String fileName) {
        return fromStream(stream, fileName, DEFAULT_CONTENT_TYPE);
    }

    public static MultipartFilePart fromStream(InputStream stream, String fileName, String contentType) {
        Objects.requireNonNull(stream, "stream must not be null");
        return new MultipartFilePart(DEFAULT_FIELD_NAME, fileName, contentType, null, stream, null, null, false);
    }

    public static MultipartFilePart fromStreamFactory(Supplier<InputStream> streamFactory, String fileName) {
        return fromStreamFactory(streamFactory, fileName, DEFAULT_CONTENT_TYPE);
    }

    public static MultipartFilePart fromStreamFactory(Supplier<InputStream> streamFactory, String fileName, String contentType) {
        Objects.requireNonNull(streamFactory, "streamFactory must not be null");
        return new MultipartFilePart(DEFAULT_FIELD_NAME, fileName, contentType, null, null, streamFactory, null, true);
    }
}
