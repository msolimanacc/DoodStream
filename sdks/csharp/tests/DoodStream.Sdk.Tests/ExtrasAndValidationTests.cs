using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Tests;

public sealed class ExtrasAndValidationTests
{
    private const string SecretKey = "validation_secret_key";

    private static (DoodStreamClient Client, StubHttpMessageHandler Handler) CreateClient(Action<DoodStreamConfig>? configure = null)
    {
        var handler = new StubHttpMessageHandler(_ => throw new InvalidOperationException("No HTTP call should have been made."));
        var config = new DoodStreamConfig(SecretKey) { RetryPolicy = RetryPolicy.None };
        configure?.Invoke(config);
        return (new DoodStreamClient(config, handler), handler);
    }

    [Theory]
    [InlineData("abc123")]
    [InlineData("/e/abc123")]
    [InlineData("e/abc123")]
    [InlineData("//dood.re/e/abc123")]
    [InlineData("https://dood.re/e/abc123")]
    [InlineData("https://dood.so/e/abc123?c_poster=old")]
    public void Extras_NormalizesFileCodeAndRewritesOrigin_WithZeroHttpCalls(string input)
    {
        var (client, handler) = CreateClient(c => c.EmbedBaseUrl = "https://mirror.example/");
        using var _ = client;

        var splash = client.Extras.BuildRemoteSplashUrl(input, "https://img.example.com/poster 1.jpg");
        var subs = client.Extras.BuildRemoteSubtitlesUrl(
            input,
            [
                new SubtitleTrack("https://subs.example.com/en.vtt", "English"),
                new SubtitleTrack("https://subs.example.com/ar.srt", "Arabic & Auto")
            ]);
        var subJson = client.Extras.BuildRemoteSubtitleJsonUrl(input, "https://subs.example.com/list.json");
        var embed = client.Extras.BuildEmbedUrl(input, new EmbedUrlOptions(PosterUrl: "https://img.example.com/p.jpg"));

        Assert.Equal(
            "https://mirror.example/e/abc123?c_poster=https%3A%2F%2Fimg.example.com%2Fposter%201.jpg",
            splash);
        Assert.Equal(
            "https://mirror.example/e/abc123?c1_file=https%3A%2F%2Fsubs.example.com%2Fen.vtt&c1_label=English&c2_file=https%3A%2F%2Fsubs.example.com%2Far.srt&c2_label=Arabic%20%26%20Auto",
            subs);
        Assert.Equal(
            "https://mirror.example/e/abc123?subtitle_json=https%3A%2F%2Fsubs.example.com%2Flist.json",
            subJson);
        Assert.Equal(
            "https://mirror.example/e/abc123?c_poster=https%3A%2F%2Fimg.example.com%2Fp.jpg",
            embed);
        Assert.Empty(handler.Requests);
    }

    [Fact]
    public void BuildEmbedUrl_WithSubtitlesAndSubtitleJson_ThrowsValidationException()
    {
        var (client, handler) = CreateClient();
        using var _ = client;

        Assert.Throws<ValidationException>(() => client.Extras.BuildEmbedUrl(
            "abc123",
            new EmbedUrlOptions(
                PosterUrl: "https://img.example.com/p.jpg",
                Subtitles: [new SubtitleTrack("https://subs.example.com/en.vtt", "English")],
                SubtitleJsonUrl: "https://subs.example.com/list.json")));

        Assert.Empty(handler.Requests);
    }

    [Theory]
    [InlineData("https://dood.re/d/abc123")]
    [InlineData("https://dood.re/e/abc123/extra")]
    [InlineData("abc/def")]
    [InlineData("abc def")]
    [InlineData("abc\tdef")]
    public void Extras_InvalidFileCodeOrPath_ThrowsValidationExceptionWithZeroHttpCalls(string invalidInput)
    {
        var (client, handler) = CreateClient();
        using var _ = client;

        Assert.Throws<ValidationException>(() =>
            client.Extras.BuildRemoteSplashUrl(invalidInput, "https://img.example.com/p.jpg"));
        Assert.Empty(handler.Requests);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    [InlineData(201)]
    public async Task FileList_InvalidPerPage_ThrowsValidationExceptionBeforeHttp(int perPage)
    {
        var ct = TestContext.Current.CancellationToken;
        var (client, handler) = CreateClient();
        using var _ = client;

        await Assert.ThrowsAsync<ValidationException>(() => client.Files.ListAsync(perPage: perPage, cancellationToken: ct));
        Assert.Empty(handler.Requests);
    }

    [Fact]
    public async Task FileList_InvalidCreated_ThrowsValidationExceptionBeforeHttp()
    {
        var ct = TestContext.Current.CancellationToken;
        var (client, handler) = CreateClient();
        using var _ = client;

        await Assert.ThrowsAsync<ValidationException>(() => client.Files.ListAsync(created: -5, cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.ListAsync(created: "", cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.ListAsync(created: "   ", cancellationToken: ct));
        Assert.Empty(handler.Requests);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public async Task EmptyFileCode_ThrowsValidationExceptionBeforeHttp(string fileCode)
    {
        var ct = TestContext.Current.CancellationToken;
        var (client, handler) = CreateClient();
        using var _ = client;

        await Assert.ThrowsAsync<ValidationException>(() => client.Files.CheckStatusAsync(fileCode, ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.GetInfoAsync(fileCode, ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.GetImagesAsync(fileCode, ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.RenameAsync(fileCode, "title", ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.MoveAsync(fileCode, "0", ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Upload.CloneFileAsync(fileCode, cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.RemoteUpload.GetStatusAsync(fileCode, ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.RemoteUpload.DeleteTransferAsync(fileCode, ct));
        Assert.Empty(handler.Requests);
    }

    [Theory]
    [InlineData("")]
    [InlineData("YYYY-MM-DD")]
    [InlineData("2027-13-01")]
    [InlineData("2027-1-1")]
    [InlineData("01-01-2027")]
    public async Task AccountStats_InvalidFromDate_ThrowsValidationExceptionBeforeHttp(string badDate)
    {
        var ct = TestContext.Current.CancellationToken;
        var (client, handler) = CreateClient();
        using var _ = client;

        await Assert.ThrowsAsync<ValidationException>(() => client.Account.GetStatsAsync(fromDate: badDate, cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Account.GetStatsAsync(toDate: badDate, cancellationToken: ct));
        Assert.Empty(handler.Requests);
    }

    [Fact]
    public async Task OtherBoundaryValidations_ThrowBeforeHttp()
    {
        var ct = TestContext.Current.CancellationToken;
        var (client, handler) = CreateClient();
        using var _ = client;

        await Assert.ThrowsAsync<ValidationException>(() => client.Files.CheckStatusAsync(Array.Empty<string>(), ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.CheckStatusAsync(["ok", ""], ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Files.SearchAsync("  ", ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Folders.CreateAsync("", cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Folders.RenameAsync("", "x", ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Folders.ListAsync("", cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.RemoteUpload.AddAsync("not-a-url", cancellationToken: ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.RemoteUpload.PerformActionsAsync(new RemoteUploadActionsOptions(), ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Upload.UploadFileAsync("", "x.mp4", ct));
        await Assert.ThrowsAsync<ValidationException>(() => client.Upload.UploadFileAsync(Stream.Null, "", cancellationToken: ct));
        Assert.Throws<ValidationException>(() => client.Extras.BuildRemoteSubtitlesUrl("abc", []));
        Assert.Throws<ValidationException>(() => new DoodStreamClient(new DoodStreamConfig("")));
        Assert.Throws<ValidationException>(() => new DoodStreamClient(new DoodStreamConfig(SecretKey) { BaseUrl = "not-a-uri" }));
        Assert.Throws<ValidationException>(() => new DoodStreamClient(new DoodStreamConfig(SecretKey) { Timeout = TimeSpan.Zero }));
        Assert.Empty(handler.Requests);
    }
}
