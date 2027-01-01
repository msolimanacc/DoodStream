# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

uploaded = client.upload.upload_file_from_path("video.mp4", fld_id: "0")
puts uploaded.file_code
