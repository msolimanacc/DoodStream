ExUnit.start()

defmodule DoodStreamSDK.TestFixtures do
  @moduledoc false

  @fixtures_dir Path.expand("../../../spec/fixtures", __DIR__)

  def read!(filename) when is_binary(filename) do
    @fixtures_dir
    |> Path.join(filename)
    |> File.read!()
  end

  def json_resp(conn, status, body, headers \\ []) do
    conn =
      Enum.reduce(headers, conn, fn {k, v}, acc ->
        Plug.Conn.put_resp_header(acc, k, v)
      end)

    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, body)
  end

  def text_resp(conn, status, body, content_type \\ "text/html") do
    conn
    |> Plug.Conn.put_resp_content_type(content_type)
    |> Plug.Conn.send_resp(status, body)
  end

  def client_for(stub, api_key \\ "test_secret_key", opts \\ []) do
    defaults = [
      req_options: [plug: {Req.Test, stub}],
      sleep_fn: fn _ms -> :ok end,
      rng_fn: fn -> 0.5 end
    ]

    DoodStreamSDK.new(api_key, Keyword.merge(defaults, opts))
  end
end
