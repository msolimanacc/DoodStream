# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

folder = client.folders.create("My Folder", parent_id: "0")
puts folder.fld_id
