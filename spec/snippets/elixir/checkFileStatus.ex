client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, statuses} = DoodStreamSDK.Files.check(client, "FILE_CODE")
IO.inspect(statuses)
