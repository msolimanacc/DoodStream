client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, result} = DoodStreamSDK.RemoteUpload.perform_actions(client, restart_errors: true)
IO.inspect(result)
