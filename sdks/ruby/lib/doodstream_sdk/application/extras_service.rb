# frozen_string_literal: true

require "uri"

module DoodStreamSDK
  # Pure, zero-network URL builders for DoodStream embed posters and remote subtitles.
  class ExtrasService
    attr_reader :embed_base_url

    def initialize(embed_base_url = DEFAULT_EMBED_BASE_URL)
      @embed_base_url = ConfigHelpers.normalize_base_url(embed_base_url, "embed_base_url")
    end

    # Extracts a bare file code from a code, `/e/{code}`, `//{host}/e/{code}`,
    # or `http(s)://{host}/e/{code}` mirror URL.
    # Checks internal whitespace on the trimmed raw input BEFORE URI.parse.
    def extract_file_code(file_code_or_embed_path)
      raw = Validation.require_non_empty(file_code_or_embed_path, "file_code_or_embed_path")

      if raw.match?(/\s/)
        raise ValidationError.new(
          "file_code_or_embed_path must not contain whitespace.",
          field: "file_code_or_embed_path"
        )
      end

      lower = raw.downcase
      if lower.start_with?("http://", "https://") || raw.start_with?("//")
        candidate = raw.start_with?("//") ? "https:#{raw}" : raw
        uri = URI.parse(candidate)
        unless %w[http https].include?(uri.scheme&.downcase) && uri.host && !uri.host.empty?
          raise ValidationError.new("Invalid embed URL.", field: "file_code_or_embed_path")
        end

        if uri.query || uri.fragment
          raise ValidationError.new(
            "Embed URL must not include a query string or fragment.",
            field: "file_code_or_embed_path"
          )
        end

        path = uri.path.to_s
        unless path.start_with?("/e/")
          raise ValidationError.new(
            "Embed URL path must start with /e/.",
            field: "file_code_or_embed_path"
          )
        end

        code = path.delete_prefix("/e/").sub(%r{/\z}, "")
      elsif raw.start_with?("/e/")
        code = raw.delete_prefix("/e/").sub(%r{/\z}, "")
      elsif raw.start_with?("/")
        raise ValidationError.new(
          "Relative embed path must start with /e/.",
          field: "file_code_or_embed_path"
        )
      else
        code = raw.sub(%r{/\z}, "")
      end

      if code.empty? || code.include?("/") || code.include?("?") || code.include?("#") || code.match?(/\s/)
        raise ValidationError.new(
          "Could not extract a valid file code without extra path segments.",
          field: "file_code_or_embed_path"
        )
      end

      code
    rescue URI::InvalidURIError
      raise ValidationError.new("Invalid embed URL.", field: "file_code_or_embed_path")
    end

    def build_remote_splash_url(file_code_or_embed_path, poster_url)
      code = extract_file_code(file_code_or_embed_path)
      valid_poster = Validation.require_http_url(poster_url, "poster_url")
      "#{@embed_base_url}/e/#{Validation.encode_component(code)}?c_poster=#{Validation.encode_component(valid_poster)}"
    end

    def build_remote_subtitles_url(file_code_or_embed_path, subtitles)
      code = extract_file_code(file_code_or_embed_path)
      query = build_subtitles_query(subtitles)
      "#{@embed_base_url}/e/#{Validation.encode_component(code)}?#{query}"
    end

    def build_remote_subtitle_json_url(file_code_or_embed_path, subtitle_json_url)
      code = extract_file_code(file_code_or_embed_path)
      valid_json = Validation.require_http_url(subtitle_json_url, "subtitle_json_url")
      "#{@embed_base_url}/e/#{Validation.encode_component(code)}?subtitle_json=#{Validation.encode_component(valid_json)}"
    end

    def build_embed_url(file_code_or_embed_path, options = nil, poster_url: nil, subtitles: nil, subtitle_json_url: nil)
      code = extract_file_code(file_code_or_embed_path)
      resolved = options || EmbedUrlOptions.new(
        poster_url: poster_url,
        subtitles: subtitles,
        subtitle_json_url: subtitle_json_url
      )

      has_subs = !resolved.subtitles.nil?
      has_json = !resolved.subtitle_json_url.nil?
      if has_subs && has_json
        raise ValidationError.new(
          "subtitles and subtitle_json_url cannot both be specified at the same time.",
          field: "options"
        )
      end

      params = []
      unless resolved.poster_url.nil?
        valid_poster = Validation.require_http_url(resolved.poster_url, "poster_url")
        params << "c_poster=#{Validation.encode_component(valid_poster)}"
      end

      if has_subs
        params << build_subtitles_query(resolved.subtitles)
      elsif has_json
        valid_json = Validation.require_http_url(resolved.subtitle_json_url, "subtitle_json_url")
        params << "subtitle_json=#{Validation.encode_component(valid_json)}"
      end

      base = "#{@embed_base_url}/e/#{Validation.encode_component(code)}"
      params.empty? ? base : "#{base}?#{params.join('&')}"
    end

    private

    def build_subtitles_query(subtitles)
      unless subtitles.is_a?(Array) && !subtitles.empty?
        raise ValidationError.new("At least one SubtitleTrack is required.", field: "subtitles")
      end

      parts = []
      subtitles.each_with_index do |track, idx|
        unless track.is_a?(SubtitleTrack)
          raise ValidationError.new("subtitles[#{idx}] must be a SubtitleTrack.", field: "subtitles[#{idx}]")
        end

        num = idx + 1
        valid_url = Validation.require_http_url(track.file_url, "subtitles[#{idx}].file_url")
        label = Validation.require_non_empty(track.label, "subtitles[#{idx}].label")
        parts << "c#{num}_file=#{Validation.encode_component(valid_url)}"
        parts << "c#{num}_label=#{Validation.encode_component(label)}"
      end
      parts.join("&")
    end
  end
end
