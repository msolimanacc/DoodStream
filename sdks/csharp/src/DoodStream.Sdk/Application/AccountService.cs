using System.Globalization;
using DoodStream.Sdk.Domain;
using DoodStream.Sdk.Infrastructure;

namespace DoodStream.Sdk.Application;

/// <summary>
/// Service for DoodStream account information, reports, and DMCA listings.
/// </summary>
public sealed class AccountService
{
    private readonly IHttpTransport _transport;
    private readonly string _apiKey;

    internal AccountService(IHttpTransport transport, string apiKey)
    {
        _transport = transport;
        _apiKey = apiKey;
    }

    /// <summary>
    /// Retrieves account metadata via <c>GET /account/info</c>.
    /// </summary>
    public async Task<AccountInfo> GetInfoAsync(CancellationToken cancellationToken = default)
    {
        var response = await _transport.GetAsync("/account/info", null, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseAccountInfo(response, _apiKey);
    }

    /// <summary>
    /// Retrieves daily account statistics via <c>GET /account/stats</c>.
    /// </summary>
    /// <param name="last">Optional number of trailing days (must be positive).</param>
    /// <param name="fromDate">Optional start date formatted strictly as <c>yyyy-MM-dd</c>.</param>
    /// <param name="toDate">Optional end date formatted strictly as <c>yyyy-MM-dd</c>.</param>
    /// <param name="cancellationToken">Cancellation token.</param>
    public async Task<IReadOnlyList<AccountStat>> GetStatsAsync(
        int? last = null,
        string? fromDate = null,
        string? toDate = null,
        CancellationToken cancellationToken = default)
    {
        var query = new Dictionary<string, string>(StringComparer.Ordinal);
        if (last.HasValue)
        {
            if (last.Value <= 0)
            {
                throw new ValidationException("last must be greater than zero.");
            }

            query["last"] = last.Value.ToString(CultureInfo.InvariantCulture);
        }

        if (fromDate is not null)
        {
            ValidateIsoDate(fromDate, nameof(fromDate));
            query["from_date"] = fromDate;
        }

        if (toDate is not null)
        {
            ValidateIsoDate(toDate, nameof(toDate));
            query["to_date"] = toDate;
        }

        var response = await _transport.GetAsync(
            "/account/stats",
            query.Count > 0 ? query : null,
            isIdempotent: true,
            cancellationToken).ConfigureAwait(false);
        return DoodStreamJson.ParseAccountStats(response, _apiKey);
    }

    /// <summary>
    /// Retrieves daily account statistics for a date range via <c>GET /account/stats</c>.
    /// </summary>
    public Task<IReadOnlyList<AccountStat>> GetStatsAsync(
        DateOnly fromDate,
        DateOnly toDate,
        CancellationToken cancellationToken = default) =>
        GetStatsAsync(
            last: null,
            fromDate: fromDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            toDate: toDate.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            cancellationToken);

    /// <summary>
    /// Retrieves DMCA-reported files via <c>GET /dmca/list</c>.
    /// </summary>
    public async Task<IReadOnlyList<DmcaItem>> GetDmcaListAsync(
        int? perPage = null,
        int? page = null,
        CancellationToken cancellationToken = default)
    {
        var query = new Dictionary<string, string>(StringComparer.Ordinal);
        if (perPage.HasValue)
        {
            if (perPage.Value <= 0)
            {
                throw new ValidationException("perPage must be greater than zero.");
            }

            query["per_page"] = perPage.Value.ToString(CultureInfo.InvariantCulture);
        }

        if (page.HasValue)
        {
            if (page.Value <= 0)
            {
                throw new ValidationException("page must be greater than zero.");
            }

            query["page"] = page.Value.ToString(CultureInfo.InvariantCulture);
        }

        var response = await _transport.GetAsync(
            "/dmca/list",
            query.Count > 0 ? query : null,
            isIdempotent: true,
            cancellationToken).ConfigureAwait(false);
        return DoodStreamJson.ParseDmcaList(response, _apiKey);
    }

    private static void ValidateIsoDate(string value, string paramName)
    {
        if (!DateOnly.TryParseExact(value, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out _))
        {
            throw new ValidationException($"{paramName} must be formatted strictly as yyyy-MM-dd.");
        }
    }
}
