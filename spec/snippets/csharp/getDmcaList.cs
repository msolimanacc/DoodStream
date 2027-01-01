using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var items = await client.Account.GetDmcaListAsync(perPage: 500, page: 1);
Console.WriteLine(items.Count);
