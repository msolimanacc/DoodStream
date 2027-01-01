# frozen_string_literal: true

require "date"
require "uri"

module DoodStreamSDK
  # Shared client-side input validation helpers.
  module Validation
    DATE_REGEX = /\A(\d{4})-(\d{2})-(\d{2})\z/
    CREATED_TIMESTAMP_REGEX = /\A(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})\z/
    NON_NEG_INT_REGEX = /\A\d+\z/

    module_function

    def require_non_empty(value, field)
      raise ValidationError.new("#{field} must be a non-empty string.", field: field) unless value.is_a?(String)

      trimmed = value.strip
      raise ValidationError.new("#{field} must not be blank.", field: field) if trimmed.empty?

      trimmed
    end

    def require_http_url(value, field)
      trimmed = require_non_empty(value, field)
      raise ValidationError.new("#{field} must not contain whitespace.", field: field) if trimmed.match?(/\s/)

      uri = URI.parse(trimmed)
      unless %w[http https].include?(uri.scheme&.downcase) && uri.host && !uri.host.empty?
        raise ValidationError.new("#{field} must be an absolute http or https URL.", field: field)
      end

      trimmed
    rescue URI::InvalidURIError
      raise ValidationError.new("#{field} must be a valid http or https URL.", field: field)
    end

    def require_positive_int(value, field)
      unless value.is_a?(Integer) && value >= 1
        raise ValidationError.new("#{field} must be an integer >= 1.", field: field)
      end

      value
    end

    def require_per_page(value, field = "per_page")
      unless value.is_a?(Integer) && value >= 1 && value <= 200
        raise ValidationError.new("#{field} must be an integer between 1 and 200.", field: field)
      end

      value
    end

    def validate_date(value, field)
      trimmed = require_non_empty(value, field)
      m = DATE_REGEX.match(trimmed)
      raise ValidationError.new("#{field} must be in YYYY-MM-DD format.", field: field) unless m

      year, month, day = m[1].to_i, m[2].to_i, m[3].to_i
      unless Date.valid_date?(year, month, day)
        raise ValidationError.new("#{field} is not a valid calendar date.", field: field)
      end

      trimmed
    end

    # Validates `created` filter as either "YYYY-MM-DD HH:MM:SS" (strict calendar date/time)
    # or a non-negative integer number of minutes ago.
    def validate_created_filter(value)
      if value.is_a?(Integer)
        raise ValidationError.new("created minutes must be >= 0.", field: "created") if value.negative?

        return value.to_s
      end

      trimmed = require_non_empty(value, "created")
      return trimmed if NON_NEG_INT_REGEX.match?(trimmed)

      m = CREATED_TIMESTAMP_REGEX.match(trimmed)
      unless m
        raise ValidationError.new(
          "created must be 'YYYY-MM-DD HH:MM:SS' or a non-negative integer minutes ago.",
          field: "created"
        )
      end

      year, month, day = m[1].to_i, m[2].to_i, m[3].to_i
      hour, min, sec = m[4].to_i, m[5].to_i, m[6].to_i
      unless Date.valid_date?(year, month, day) && hour <= 23 && min <= 59 && sec <= 59
        raise ValidationError.new("created is not a valid calendar date/time.", field: "created")
      end

      trimmed
    end

    def join_file_codes(file_codes, field = "file_code")
      if file_codes.is_a?(String)
        return require_non_empty(file_codes, field)
      end

      unless file_codes.is_a?(Array) && !file_codes.empty?
        raise ValidationError.new("#{field} must be a non-empty string or array of strings.", field: field)
      end

      codes = file_codes.map { |c| require_non_empty(c, field) }
      codes.join(",")
    end

    def encode_component(value)
      URI.encode_www_form_component(value.to_s).gsub("+", "%20")
    end
  end
end
