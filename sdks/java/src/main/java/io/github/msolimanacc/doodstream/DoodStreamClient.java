package io.github.msolimanacc.doodstream;

import io.github.msolimanacc.doodstream.application.*;
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig;
import io.github.msolimanacc.doodstream.domain.HttpTransport;
import io.github.msolimanacc.doodstream.infrastructure.JdkHttpTransport;
import io.github.msolimanacc.doodstream.infrastructure.RetryingHttpTransport;

import java.util.Objects;

/**
 * Primary entry point for the DoodStream Java 21/25 LTS SDK.
 */
public final class DoodStreamClient implements AutoCloseable {

    private final DoodStreamConfig config;
    private final HttpTransport transport;
    private final boolean ownsTransport;

    private final AccountService accountService;
    private final UploadService uploadService;
    private final RemoteUploadService remoteUploadService;
    private final FolderService folderService;
    private final FileService fileService;
    private final ExtrasService extrasService;

    public DoodStreamClient(String apiKey) {
        this(DoodStreamConfig.builder(apiKey).build());
    }

    public DoodStreamClient(DoodStreamConfig config) {
        this.config = Objects.requireNonNull(config, "config must not be null");
        final HttpTransport baseTransport;
        if (config.httpTransport() != null) {
            baseTransport = config.httpTransport();
            this.ownsTransport = false;
        } else {
            baseTransport = new JdkHttpTransport(config);
            this.ownsTransport = true;
        }
        this.transport = new RetryingHttpTransport(
                baseTransport,
                config.retryPolicy(),
                config.apiKey(),
                config.sleeper(),
                config.rateLimiter()
        );
        this.accountService = new AccountService(transport, config.apiKey());
        this.uploadService = new UploadService(transport, config.apiKey());
        this.remoteUploadService = new RemoteUploadService(transport, config.apiKey());
        this.folderService = new FolderService(transport, config.apiKey());
        this.fileService = new FileService(transport, config.apiKey());
        this.extrasService = new ExtrasService(config.embedBaseUrl());
    }

    public DoodStreamConfig config() {
        return config;
    }

    public AccountService account() {
        return accountService;
    }

    public UploadService upload() {
        return uploadService;
    }

    public RemoteUploadService remoteUpload() {
        return remoteUploadService;
    }

    public FolderService folders() {
        return folderService;
    }

    public FileService files() {
        return fileService;
    }

    public ExtrasService extras() {
        return extrasService;
    }

    @Override
    public void close() {
        if (ownsTransport) {
            transport.close();
        }
    }
}
