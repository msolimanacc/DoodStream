client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, statuses} = DoodStreamSDK.RemoteUpload.status(client, "FILE_CODE")
IO.inspect(statuses)
