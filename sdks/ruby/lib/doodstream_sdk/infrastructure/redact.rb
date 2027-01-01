# frozen_string_literal: true

require "uri"

module DoodStreamSDK
  # Secret-redaction and multipart header sanitization helpers.
  module Redact
    REDACTED_PLACEHOLDER = "[REDACTED]"
    DEFAULT_SNIPPET_MAX_LEN = 300

    module_function

    # Redacts API keys from arbitrary text across:
    # 1. Exact key occurrences (raw, form-encoded, and %20-encoded),
    # 2. JSON "api_key" / "key" string values (preserving closing quote),
    # 3. Query/form api_key=... / key=... pairs,
    # 4. Bare ?{api_key} segments (preserving trailing & or delimiter).
    def redact_api_key(input, api_key)
      str = input.to_s
      return "" if str.empty?

      out = str.dup.force_encoding(Encoding::UTF_8)
      out = out.encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless out.valid_encoding?

      if api_key.is_a?(String) && !api_key.empty?
        out = out.gsub(api_key, REDACTED_PLACEHOLDER)
        encoded = URI.encode_www_form_component(api_key)
        out = out.gsub(encoded, REDACTED_PLACEHOLDER) if encoded != api_key
        encoded_20 = encoded.gsub("+", "%20")
        out = out.gsub(encoded_20, REDACTED_PLACEHOLDER) if encoded_20 != encoded && encoded_20 != api_key
      end

      out = redact_json_keys(out)
      out = redact_form_keys(out)
      redact_bare_query_token(out)
    end

    # Redacts secrets BEFORE trimming and truncating to max_len characters.
    def create_snippet(body, api_key, max_len: DEFAULT_SNIPPET_MAX_LEN)
      return "" if body.nil?

      raw = body.to_s
      return "" if raw.empty?

      limit = max_len.to_i.positive? ? max_len.to_i : DEFAULT_SNIPPET_MAX_LEN
      redacted = redact_api_key(raw, api_key).strip
      return "" if redacted.empty?

      if redacted.length > limit
        "#{redacted[0, limit]}..."
      else
        redacted
      end
    end

    # Strips ASCII control characters (0x00..0x1F, 0x7F), including CR and LF.
    def strip_control_chars(value)
      value.to_s.gsub(/[\x00-\x1f\x7f]/, "")
    end

    # Strips ASCII control characters (including CR/LF) and escapes `\` before `"`.
    def escape_multipart_filename(name)
      cleaned = strip_control_chars(name)
      cleaned.gsub("\\", "\\\\\\\\").gsub('"', '\\"')
    end

    # Strips ASCII control characters (CR, LF, NUL, etc.) from multipart Content-Type values.
    def sanitize_content_type(content_type)
      strip_control_chars(content_type).strip
    end

    # Strips CR and LF characters from multipart text form values.
    def sanitize_form_value(value)
      value.to_s.delete("\r\n")
    end

    def redact_json_keys(input)
      input.gsub(/"(api_key|key)"(\s*:\s*")((?:\\.|[^"\\])*)"/i) do
        "\"#{$1}\"#{$2}#{REDACTED_PLACEHOLDER}\""
      end
    end
    private_class_method :redact_json_keys

    def redact_form_keys(input)
      input.gsub(/(^|[\s,;&?])(api_key|key)=([^\s&"'#,]+)/i) do
        "#{$1}#{$2}=#{REDACTED_PLACEHOLDER}"
      end
    end
    private_class_method :redact_form_keys

    def redact_bare_query_token(input)
      input.gsub(/\?([^=&\s"'#]+)/) do
        "?#{REDACTED_PLACEHOLDER}"
      end
    end
    private_class_method :redact_bare_query_token
  end
end
