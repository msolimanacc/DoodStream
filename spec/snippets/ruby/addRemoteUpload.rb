# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

added = client.remote_upload.add(
  "https://example.org/video.mp4",
  fld_id: "0",
  new_title: "Sample Video"
)
puts added.file_code
