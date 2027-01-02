package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.AccountInfo
import io.github.msolimanacc.doodstream.domain.AccountStat
import io.github.msolimanacc.doodstream.domain.DmcaItem
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson
import kotlin.time.Duration

/**
 * Account profile, daily stats, and DMCA report operations (3 idempotent read GETs).
 */
class AccountService internal constructor(
    private val transport: HttpTransport,
    private val apiKey: String,
    private val maxRetryAfter: Duration,
) {
    /** `GET /account/info` */
    suspend fun getInfo(): AccountInfo {
        val response = transport.get("/account/info", mapOf("key" to apiKey), isIdempotent = true)
        return DoodStreamJson.parseAccountInfo(response, apiKey, maxRetryAfter)
    }

    /** `GET /account/stats` */
    suspend fun getStats(
        last: Int? = null,
        fromDate: String? = null,
        toDate: String? = null,
    ): List<AccountStat> {
        Validation.requirePositive(last, "last")
        val cleanFrom = Validation.validateDateOnly(fromDate, "fromDate")
        val cleanTo = Validation.validateDateOnly(toDate, "toDate")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "last" to last?.toString(),
            "from_date" to cleanFrom,
            "to_date" to cleanTo,
        )
        val response = transport.get("/account/stats", query, isIdempotent = true)
        return DoodStreamJson.parseAccountStats(response, apiKey, maxRetryAfter)
    }

    /** `GET /dmca/list` */
    suspend fun getDmcaList(
        perPage: Int? = null,
        page: Int? = null,
    ): List<DmcaItem> {
        Validation.requirePositive(perPage, "perPage")
        Validation.requirePositive(page, "page")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "per_page" to perPage?.toString(),
            "page" to page?.toString(),
        )
        val response = transport.get("/dmca/list", query, isIdempotent = true)
        return DoodStreamJson.parseDmcaList(response, apiKey, maxRetryAfter)
    }

    override fun toString(): String = "AccountService()"
}
