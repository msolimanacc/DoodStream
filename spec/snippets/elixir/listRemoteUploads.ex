client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, transfers} = DoodStreamSDK.RemoteUpload.list(client)
IO.inspect(transfers)
