package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Account endpoints: {@code /account/info}, {@code /account/stats}, and {@code /dmca/list}.
 */
public final class AccountService {

    private final HttpTransport transport;
    private final String apiKey;

    public AccountService(HttpTransport transport, String apiKey) {
        this.transport = transport;
        this.apiKey = apiKey;
    }

    public AccountInfo getInfo() {
        HttpResponse resp = transport.get("/account/info", Map.of(), true);
        return DoodStreamJson.parseAccountInfo(resp, apiKey);
    }

    public List<AccountStat> getStats() {
        return getStats(null);
    }

    public List<AccountStat> getStats(AccountStatsOptions options) {
        Map<String, String> query = new LinkedHashMap<>();
        if (options != null) {
            if (options.last() != null) {
                ValidationUtils.requirePositive(options.last(), "last");
                query.put("last", Integer.toString(options.last()));
            }
            if (options.fromDate() != null) {
                query.put("from_date", ValidationUtils.validateIsoDate(options.fromDate(), "from_date"));
            }
            if (options.toDate() != null) {
                query.put("to_date", ValidationUtils.validateIsoDate(options.toDate(), "to_date"));
            }
        }
        HttpResponse resp = transport.get("/account/stats", query, true);
        return DoodStreamJson.parseAccountStats(resp, apiKey);
    }

    public List<DmcaItem> getDmcaList() {
        return getDmcaList(null);
    }

    public List<DmcaItem> getDmcaList(PaginationOptions options) {
        Map<String, String> query = new LinkedHashMap<>();
        if (options != null) {
            if (options.perPage() != null) {
                ValidationUtils.requirePositive(options.perPage(), "per_page");
                query.put("per_page", Integer.toString(options.perPage()));
            }
            if (options.page() != null) {
                ValidationUtils.requirePositive(options.page(), "page");
                query.put("page", Integer.toString(options.page()));
            }
        }
        HttpResponse resp = transport.get("/dmca/list", query, true);
        return DoodStreamJson.parseDmcaList(resp, apiKey);
    }
}
