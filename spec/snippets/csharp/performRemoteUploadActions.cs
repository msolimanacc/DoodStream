using DoodStream.Sdk;
using DoodStream.Sdk.Domain;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var result = await client.RemoteUpload.PerformActionsAsync(
    new RemoteUploadActionsOptions(RestartErrors: true));
Console.WriteLine(result.Msg);
