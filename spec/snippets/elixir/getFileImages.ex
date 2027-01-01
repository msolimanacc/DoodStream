client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, images} = DoodStreamSDK.Files.images(client, "FILE_CODE")
IO.inspect(images)
