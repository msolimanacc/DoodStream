package io.github.msolimanacc.doodstream.infrastructure

import io.ktor.client.engine.HttpClientEngineFactory

/**
 * Provides the platform-default Ktor HTTP engine:
 * - Android & JVM: OkHttp
 * - Apple (iOS & macOS): Darwin
 */
expect fun createDefaultHttpEngine(): HttpClientEngineFactory<*>

/**
 * Returns the current UTC epoch time in milliseconds (used for HTTP-date `Retry-After` parsing).
 */
expect fun currentEpochMillis(): Long
