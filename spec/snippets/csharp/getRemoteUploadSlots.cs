using DoodStream.Sdk;

var apiKey = Environment.GetEnvironmentVariable("DOODSTREAM_API_KEY")
    ?? throw new InvalidOperationException("DOODSTREAM_API_KEY is not set.");
using var client = new DoodStreamClient(apiKey);

var slots = await client.RemoteUpload.GetSlotsAsync();
Console.WriteLine($"{slots.UsedSlots}/{slots.TotalSlots}");
