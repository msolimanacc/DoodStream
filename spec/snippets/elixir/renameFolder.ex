client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, ok} = DoodStreamSDK.Folders.rename(client, "FOLDER_ID", "Renamed Folder")
IO.inspect(ok)
