# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

slots = client.remote_upload.slots
p slots
