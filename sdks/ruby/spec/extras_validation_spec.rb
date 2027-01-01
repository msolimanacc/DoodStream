# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe DoodStreamSDK::ExtrasService do
  let(:extras) { described_class.new("https://dood.so/") }
  let(:poster) { "https://cdn.example.com/poster.jpg" }
  let(:sub_json) { "https://cdn.example.com/subs.json" }
  let(:sub_en) { DoodStreamSDK::SubtitleTrack.new(file_url: "https://cdn.example.com/en.vtt", label: "English") }
  let(:sub_ar) { DoodStreamSDK::SubtitleTrack.new(file_url: "https://cdn.example.com/ar.vtt", label: "Arabic") }

  it "builds splash, subtitles, subtitle_json, and combined embed URLs with zero network calls" do
    splash = extras.build_remote_splash_url("abc123", poster)
    expect(splash).to eq("https://dood.so/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg")

    subs = extras.build_remote_subtitles_url("/e/abc123", [sub_en, sub_ar])
    expect(subs).to eq(
      "https://dood.so/e/abc123?c1_file=https%3A%2F%2Fcdn.example.com%2Fen.vtt&c1_label=English" \
      "&c2_file=https%3A%2F%2Fcdn.example.com%2Far.vtt&c2_label=Arabic"
    )

    json_url = extras.build_remote_subtitle_json_url("https://dood.re/e/abc123", sub_json)
    expect(json_url).to eq("https://dood.so/e/abc123?subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json")

    opts = DoodStreamSDK::EmbedUrlOptions.new(poster_url: poster, subtitles: [sub_en])
    combined = extras.build_embed_url("//dood.to/e/abc123", opts)
    expect(combined).to eq(
      "https://dood.so/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg" \
      "&c1_file=https%3A%2F%2Fcdn.example.com%2Fen.vtt&c1_label=English"
    )

    kw_combined = extras.build_embed_url("abc123", poster_url: poster, subtitle_json_url: sub_json)
    expect(kw_combined).to eq(
      "https://dood.so/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg" \
      "&subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json"
    )
  end

  it "rejects internal whitespace before URI.parse, extra segments, and non-/e/ absolute or relative URLs" do
    invalid_inputs = [
      "",
      "   ",
      "abc 123",
      "https://dood.re/e/abc 123",
      "https://dood.re/d/abc123",
      "https://dood.re/e/abc123/extra",
      "https://dood.re/e/abc123?foo=bar",
      "https://dood.re/e/abc123#frag",
      "/d/abc123",
      "/e/",
      "/e/abc/def",
      "abc/def"
    ]

    invalid_inputs.each do |bad|
      expect { extras.build_remote_splash_url(bad, poster) }
        .to raise_error(DoodStreamSDK::ValidationError), "Expected #{bad.inspect} to fail validation"
    end
  end

  it "rejects simultaneous subtitles and subtitle_json_url" do
    expect do
      extras.build_embed_url("abc123", subtitles: [sub_en], subtitle_json_url: sub_json)
    end.to raise_error(DoodStreamSDK::ValidationError)
  end

  it "rejects empty subtitles list and non-http URLs" do
    expect { extras.build_remote_subtitles_url("abc123", []) }.to raise_error(DoodStreamSDK::ValidationError)
    expect { extras.build_remote_splash_url("abc123", "javascript:alert(1)") }.to raise_error(DoodStreamSDK::ValidationError)
    expect { extras.build_remote_subtitle_json_url("abc123", "ftp://example.com/s.json") }.to raise_error(DoodStreamSDK::ValidationError)
  end
end
