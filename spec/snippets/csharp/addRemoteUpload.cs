using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var added = await client.RemoteUpload.AddAsync(
    "https://example.org/video.mp4",
    folderId: "0",
    newTitle: "Sample Video");
Console.WriteLine(added.FileCode);
