using DoodStream.Sdk.Domain;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace DoodStream.Sdk;

/// <summary>
/// Dependency injection registration extensions for <see cref="DoodStreamClient"/>.
/// </summary>
public static class ServiceCollectionExtensions
{
    /// <summary>
    /// The named <see cref="HttpClient"/> registration used by <see cref="DoodStreamClient"/>.
    /// </summary>
    public const string HttpClientName = "DoodStream.Sdk";

    /// <summary>
    /// Registers <see cref="DoodStreamClient"/> using <see cref="IHttpClientFactory"/> for connection pooling and handler rotation.
    /// </summary>
    /// <param name="services">The service collection to configure.</param>
    /// <param name="configure">Action configuring <see cref="DoodStreamConfig"/>.</param>
    /// <returns>The updated <see cref="IServiceCollection"/> for chaining.</returns>
    public static IServiceCollection AddDoodStream(
        this IServiceCollection services,
        Action<DoodStreamConfig> configure)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configure);

        services.AddOptions<DoodStreamConfig>().Configure(configure);
        services.AddHttpClient(HttpClientName, static client =>
        {
            client.Timeout = Timeout.InfiniteTimeSpan;
        });

        services.AddTransient<DoodStreamClient>(static sp =>
        {
            var config = sp.GetRequiredService<IOptions<DoodStreamConfig>>().Value;
            var factory = sp.GetRequiredService<IHttpClientFactory>();
            var httpClient = factory.CreateClient(HttpClientName);
            return new DoodStreamClient(config, httpClient, ownsHttpClient: true);
        });

        return services;
    }
}
