using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var folder = await client.Folders.CreateAsync("My Folder", parentId: "0");
Console.WriteLine(folder.FolderId);
