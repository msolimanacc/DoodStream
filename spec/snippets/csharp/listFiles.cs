using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var page = await client.Files.ListAsync(page: 1, perPage: 100, folderId: "0");
Console.WriteLine(page.Files.Count);
