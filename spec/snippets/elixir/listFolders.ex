client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, contents} = DoodStreamSDK.Folders.list(client, fld_id: "0", only_folders: false)
IO.inspect(contents)
