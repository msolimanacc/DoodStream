package io.github.msolimanacc.doodstream

import io.github.msolimanacc.doodstream.application.AccountService
import io.github.msolimanacc.doodstream.application.ExtrasService
import io.github.msolimanacc.doodstream.application.FileService
import io.github.msolimanacc.doodstream.application.FolderService
import io.github.msolimanacc.doodstream.application.RemoteUploadService
import io.github.msolimanacc.doodstream.application.UploadService
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.DoodStreamException
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.infrastructure.KtorHttpTransport
import io.github.msolimanacc.doodstream.infrastructure.RetryingHttpTransport

/**
 * Full Kotlin Multiplatform client for the DoodStream API (Android, JVM, iOS, macOS).
 */
class DoodStreamClient(
    config: DoodStreamConfig,
) : AutoCloseable {
    constructor(apiKey: String) : this(DoodStreamConfig(apiKey = apiKey))

    private val baseUrl: String = config.baseUrl
    private val embedBaseUrl: String = config.embedBaseUrl
    private val transport: HttpTransport

    val account: AccountService
    val upload: UploadService
    val remoteUpload: RemoteUploadService
    val folders: FolderService
    val files: FileService
    val extras: ExtrasService

    init {
        val rawTransport = config.transport ?: KtorHttpTransport(config)
        // Always wrap in RetryingHttpTransport so RateLimiter runs once per attempt even on custom transports.
        transport = RetryingHttpTransport(
            inner = rawTransport,
            policy = config.retryPolicy,
            apiKey = config.apiKey,
            sleeper = config.sleeper,
            randomProvider = config.randomProvider,
            rateLimiter = config.rateLimiter,
        )
        val maxRetryAfter = config.retryPolicy.maxRetryAfter
        account = AccountService(transport, config.apiKey, maxRetryAfter)
        upload = UploadService(transport, config.apiKey, maxRetryAfter)
        remoteUpload = RemoteUploadService(transport, config.apiKey, maxRetryAfter)
        folders = FolderService(transport, config.apiKey, maxRetryAfter)
        files = FileService(transport, config.apiKey, maxRetryAfter)
        extras = ExtrasService(config.embedBaseUrl)
    }

    override fun close() {
        transport.close()
    }

    override fun toString(): String =
        "DoodStreamClient(apiKey=${DoodStreamException.REDACTED_MARKER}, baseUrl=$baseUrl, embedBaseUrl=$embedBaseUrl)"
}
