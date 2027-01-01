# frozen_string_literal: true

require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

page = client.files.list(page: 1, per_page: 100, fld_id: "0")
p page
