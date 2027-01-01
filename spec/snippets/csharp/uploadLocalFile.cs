using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var uploaded = await client.Upload.UploadFileAsync("video.mp4", folderId: "0");
Console.WriteLine(uploaded[0].FileCode);
