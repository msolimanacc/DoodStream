client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, matches} = DoodStreamSDK.Files.search(client, "sample")
IO.inspect(matches)
