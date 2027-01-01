# frozen_string_literal: true

require_relative "lib/doodstream_sdk/version"

Gem::Specification.new do |spec|
  spec.name          = "doodstream-sdk"
  spec.version       = DoodStreamSDK::VERSION
  spec.authors       = ["msolimanacc"]
  spec.summary       = "Official Ruby SDK for the DoodStream API"
  spec.description   = "Modern Ruby SDK for the DoodStream API with immutable Data.define models, Faraday streaming uploads, strict envelope validation, idempotency-safe retries, API-key redaction, and zero-network embed URL builders."
  spec.homepage      = "https://github.com/msolimanacc/DoodStream"
  spec.license       = "MIT"

  # Compatible with Ruby 3.2+ (Data.define); README and CI target Ruby 3.4 / 4.0 / 4.1.
  spec.required_ruby_version = ">= 3.2"

  spec.files         = Dir.glob("lib/**/*.rb") + %w[README.md doodstream-sdk.gemspec]
  spec.require_paths = ["lib"]

  spec.add_dependency "faraday", "~> 2.10"
  spec.add_dependency "faraday-multipart", "~> 1.0"

  spec.add_development_dependency "rspec", "~> 3.13"
  spec.add_development_dependency "webmock"
end
