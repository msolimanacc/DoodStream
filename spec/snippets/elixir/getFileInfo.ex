client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, info} = DoodStreamSDK.Files.info(client, "FILE_CODE")
IO.inspect(info)
