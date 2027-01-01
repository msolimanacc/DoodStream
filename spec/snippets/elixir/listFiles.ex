client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, page} = DoodStreamSDK.Files.list(client, page: 1, per_page: 100, fld_id: "0")
IO.inspect(page)
