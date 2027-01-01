client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, slots} = DoodStreamSDK.RemoteUpload.slots(client)
IO.inspect(slots)
