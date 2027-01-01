# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

ok = client.folders.rename("FOLDER_ID", "Renamed Folder")
puts ok
