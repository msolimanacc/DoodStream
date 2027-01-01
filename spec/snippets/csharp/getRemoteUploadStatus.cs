using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var statuses = await client.RemoteUpload.GetStatusAsync("FILE_CODE");
Console.WriteLine(statuses.Count);
