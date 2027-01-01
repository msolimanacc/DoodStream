using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var cloned = await client.Upload.CloneFileAsync("FILE_CODE", folderId: "0");
Console.WriteLine(cloned.FileCode);
