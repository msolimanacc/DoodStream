defmodule DoodStreamSDK.ExtrasValidationTest do
  use ExUnit.Case, async: true

  alias DoodStreamSDK.Domain.EmbedUrlOptions
  alias DoodStreamSDK.Domain.SubtitleTrack
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Extras
  alias DoodStreamSDK.Files
  alias DoodStreamSDK.Account
  alias DoodStreamSDK.TestFixtures

  setup {Req.Test, :verify_on_exit!}

  test "Extras.extract_file_code handles bare codes, paths, mirrors, and rejects invalid inputs" do
    assert {:ok, "abc123"} = Extras.extract_file_code("abc123")
    assert {:ok, "abc123"} = Extras.extract_file_code("  /e/abc123  ")
    assert {:ok, "abc123"} = Extras.extract_file_code("/e/abc123/")
    assert {:ok, "abc123"} = Extras.extract_file_code("//dood.re/e/abc123")
    assert {:ok, "abc123"} = Extras.extract_file_code("https://dood.re/e/abc123")

    for bad <- [
          "",
          "   ",
          "abc 123",
          "https://dood.re/e/abc 123",
          "https://dood.re/d/abc123",
          "https://dood.re/e/abc123/extra",
          "https://dood.re/e/abc123//",
          "https://dood.re/e/abc123?foo=1",
          "https://dood.re/e/abc123#frag",
          "/d/abc123"
        ] do
      assert {:error, %Error{type: :validation}} = Extras.extract_file_code(bad)
    end
  end

  test "Extras builders rewrite mirror origins, path-escape code, and reject conflicting subtitle options" do
    client = TestFixtures.client_for(__MODULE__, "key", embed_base_url: "https://embed.example.com/")
    poster = "https://cdn.example.com/poster.jpg"
    json_url = "https://cdn.example.com/subs.json"

    tracks = [
      %SubtitleTrack{file_url: "https://cdn.example.com/en.srt", label: "English"},
      %SubtitleTrack{file_url: "https://cdn.example.com/ar.vtt", label: "Arabic UI"}
    ]

    assert {:ok, splash} = Extras.build_remote_splash_url(client, "https://dood.re/e/abc123", poster)
    assert splash == "https://embed.example.com/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg"

    assert {:ok, subs_url} = Extras.build_remote_subtitles_url(client, "/e/abc123", tracks)

    assert subs_url ==
             "https://embed.example.com/e/abc123?c1_file=https%3A%2F%2Fcdn.example.com%2Fen.srt&c1_label=English" <>
               "&c2_file=https%3A%2F%2Fcdn.example.com%2Far.vtt&c2_label=Arabic%20UI"

    assert {:ok, sub_json} = Extras.build_remote_subtitle_json_url(client, "abc123", json_url)
    assert sub_json == "https://embed.example.com/e/abc123?subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json"

    assert {:ok, escaped} = Extras.build_remote_splash_url("abc%20def", poster)
    assert String.starts_with?(escaped, "https://dood.so/e/abc%2520def?c_poster=")

    assert {:ok, combined} =
             Extras.build_embed_url(client, "https://dood.re/e/abc123", %EmbedUrlOptions{
               poster_url: poster,
               subtitles: [hd(tracks)]
             })

    assert String.starts_with?(combined, "https://embed.example.com/e/abc123?c_poster=")
    assert String.contains?(combined, "&c1_file=")

    assert {:error, %Error{type: :validation}} =
             Extras.build_embed_url(client, "abc123",
               poster_url: poster,
               subtitles: tracks,
               subtitle_json_url: json_url
             )
  end

  test "created filter validates strict calendar timestamps and non-negative minutes" do
    client = TestFixtures.client_for(__MODULE__)

    for bad <- [
          "2026-13-01 00:00:00",
          "2026-02-30 12:00:00",
          "2026-01-01 24:00:00",
          "2026-01-01T12:00:00",
          -1,
          "not-a-date"
        ] do
      assert {:error, %Error{type: :validation, field: "created"}} = Files.list(client, created: bad)
    end

    for good <- ["2026-02-28 23:59:59", "0", 0, 120] do
      Req.Test.expect(__MODULE__, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)
        assert conn.query_params["created"] == to_string(good)
        TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_list.json"))
      end)

      assert {:ok, _} = Files.list(client, created: good)
    end
  end

  test "per_page bounds and Config validation" do
    client = TestFixtures.client_for(__MODULE__)

    assert {:error, %Error{type: :validation, field: "per_page"}} = Files.list(client, per_page: 0)
    assert {:error, %Error{type: :validation, field: "per_page"}} = Files.list(client, per_page: 201)
    assert {:error, %Error{type: :validation, field: "from_date"}} = Account.stats(client, from_date: "2026-02-30")

    assert_raise Error, fn -> DoodStreamSDK.new("") end
    assert_raise Error, fn -> DoodStreamSDK.new("key", base_url: "ftp://invalid.example.com") end
    assert_raise Error, fn -> DoodStreamSDK.new("key", embed_base_url: "not a url") end
  end
end
