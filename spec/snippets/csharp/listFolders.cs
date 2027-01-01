using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var contents = await client.Folders.ListAsync(folderId: "0", onlyFolders: false);
Console.WriteLine($"{contents.Folders.Count} folders, {contents.Files.Count} files");
