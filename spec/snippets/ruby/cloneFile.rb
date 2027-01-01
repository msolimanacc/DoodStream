# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

cloned = client.upload.clone_file("FILE_CODE", fld_id: "0")
puts cloned.file_code
