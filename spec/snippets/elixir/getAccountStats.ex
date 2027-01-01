client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, stats} = DoodStreamSDK.Account.stats(client, last: 7)
IO.inspect(stats)
