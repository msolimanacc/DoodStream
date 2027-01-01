client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, info} = DoodStreamSDK.Account.info(client)
IO.inspect(info)
