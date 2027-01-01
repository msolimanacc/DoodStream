using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var transfers = await client.RemoteUpload.ListAsync();
Console.WriteLine(transfers.Count);
