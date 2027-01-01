# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

ok = client.files.rename("FILE_CODE", "New Video Title")
puts ok
