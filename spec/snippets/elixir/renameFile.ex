client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, ok} = DoodStreamSDK.Files.rename(client, "FILE_CODE", "New Video Title")
IO.inspect(ok)
