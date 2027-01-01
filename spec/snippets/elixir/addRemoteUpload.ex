client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, added} =
  DoodStreamSDK.RemoteUpload.add(client, "https://example.org/video.mp4",
    fld_id: "0",
    new_title: "Sample Video"
  )

IO.puts(added.file_code)
