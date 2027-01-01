client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, uploaded} = DoodStreamSDK.Upload.upload_file_from_path(client, "video.mp4", fld_id: "0")
IO.puts(uploaded.file_code)
