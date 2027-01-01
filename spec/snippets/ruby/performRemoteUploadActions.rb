# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

result = client.remote_upload.perform_actions(restart_errors: true)
p result
