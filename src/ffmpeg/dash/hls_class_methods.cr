require "json"

module FFMPEG
  module DASH
    # Provides helper methods for building HLS (M3U8) playlist lines.
    module HLSClassMethods
      # Quotes a value for use in an M3U8 attribute list
      # (JSON string quoting, per RFC 8216).
      private def quote(value) : String?
        return if value.nil?

        value.to_s.to_json
      end

      # Builds a `#TAG:KEY=VALUE,...` line, dropping `nil` values.
      private def m3u8t(tag : String, attributes : Hash) : String
        pairs = attributes.compact_map do |key, value|
          "#{key}=#{value}" unless value.nil?
        end
        "##{tag}:#{pairs.join(',')}"
      end

      # Builds a `#TAG:value,...` line.
      private def m3u8t(tag : String, attributes : Array) : String
        "##{tag}:#{attributes.join(',')}"
      end
    end
  end
end
