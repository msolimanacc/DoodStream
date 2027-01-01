client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, cloned} = DoodStreamSDK.Upload.clone_file(client, "FILE_CODE", fld_id: "0")
IO.puts(cloned.file_code)
