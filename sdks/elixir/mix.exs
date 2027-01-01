defmodule DoodStreamSDK.MixProject do
  use Mix.Project

  @version "1.0.0"
  @source_url "https://github.com/msolimanacc/DoodStream"

  def project do
    [
      app: :doodstream_sdk,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: description(),
      package: package(),
      name: "DoodStreamSDK",
      source_url: @source_url
    ]
  end

  def application do
    [
      extra_applications: [:crypto]
    ]
  end

  defp deps do
    [
      {:req, "~> 0.7"},
      {:plug, "~> 1.16", only: :test}
    ]
  end

  defp description do
    "Idiomatic Elixir 1.18–1.20 / OTP 27–29 SDK for the DoodStream HTTP API using Req and built-in JSON."
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib mix.exs .formatter.exs README.md)
    ]
  end
end
