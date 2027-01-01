client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, items} = DoodStreamSDK.Account.dmca_list(client, per_page: 500, page: 1)
IO.inspect(items)
