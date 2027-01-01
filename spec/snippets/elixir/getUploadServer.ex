client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, server_url} = DoodStreamSDK.Upload.server(client)
IO.puts(server_url)
