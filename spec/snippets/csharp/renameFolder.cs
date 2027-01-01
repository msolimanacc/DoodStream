using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var ok = await client.Folders.RenameAsync("FOLDER_ID", "Renamed Folder");
Console.WriteLine(ok);
