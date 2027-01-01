client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, folder} = DoodStreamSDK.Folders.create(client, "My Folder", parent_id: "0")
IO.puts(folder.fld_id)
