package io.github.msolimanacc.doodstream.infrastructure

import io.ktor.client.engine.HttpClientEngineFactory
import io.ktor.client.engine.okhttp.OkHttp

actual fun createDefaultHttpEngine(): HttpClientEngineFactory<*> = OkHttp

actual fun currentEpochMillis(): Long = System.currentTimeMillis()
