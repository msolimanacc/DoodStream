client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, ok} = DoodStreamSDK.Files.move(client, "FILE_CODE", "0")
IO.inspect(ok)
