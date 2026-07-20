require "uri"
require "xml"

require "../rational"
require "./hls_class_methods"
require "./representation"

module FFMPEG
  module DASH
    # Represents an Adaptation Set in a DASH manifest.
    class AdaptationSet
      include HLSClassMethods

      # The manifest this adaptation set belongs to.
      getter manifest : Manifest

      # The underlying `<AdaptationSet>` XML node.
      getter node : XML::Node

      def initialize(@manifest : Manifest, @node : XML::Node)
      end

      # Returns the ID of the adaptation set.
      def id : Int32?
        @node["id"]?.try(&.to_i32?)
      end

      # Returns the pixel aspect ratio of the adaptation set (e.g. `"16:9"`).
      def par : String?
        @node["par"]?
      end

      # Returns the language of the adaptation set (e.g. `"und"`, `"en"`).
      def lang : String?
        @node["lang"]?
      end

      # Returns the content type of the adaptation set
      # (e.g. `"audio"`, `"video"`).
      def content_type : String?
        @node["contentType"]?
      end

      # Returns the max width of the adaptation set in pixels.
      def max_width : Int32?
        @node["maxWidth"]?.try(&.to_i32?)
      end

      # Returns the max height of the adaptation set in pixels.
      def max_height : Int32?
        @node["maxHeight"]?.try(&.to_i32?)
      end

      # Returns the frame rate of the adaptation set
      # (e.g. `30000/1001` as a `FFMPEG::Rational`).
      def frame_rate : Rational?
        @node["frameRate"]?.try { |value| Rational.parse?(value) }
      end

      # Returns the representations in the adaptation set.
      def representations : Array(Representation)
        @representations ||= @node
          .xpath_nodes("./xmlns:Representation", @manifest.xmlns)
          .map { |node| Representation.new(self, node) }
      end

      # Sets the base URL for all representations in the adaptation set.
      def base_url=(value : String?) : Nil
        representations.each(&.base_url=(value))
      end

      # Sets the segment query for all representations in the adaptation set.
      def segment_query=(value : String?) : Nil
        representations.each(&.segment_query=(value))
      end

      # Returns the adaptation set as an M3U8 (HLS) `EXT-X-MEDIA` entry.
      # Returns `nil` for non-audio/video sets or without representations.
      #
      # NOTE: Currently only audio and video representations are supported.
      #
      # See https://datatracker.ietf.org/doc/html/rfc8216
      def to_m3u8mt(group_id : String? = content_type, default : Bool = true, autoselect : Bool = true) : String?
        return unless content_type.in?("audio", "video")

        first = representations.first?
        return unless first

        url = "stream#{first.id}.m3u8"
        if base = first.base_url
          url = URI.parse(base).resolve(url).to_s
        end

        m3u8t("EXT-X-MEDIA", {
          "TYPE"       => content_type.try(&.upcase),
          "GROUP-ID"   => quote(group_id),
          "NAME"       => quote(lang || "und"),
          "LANGUAGE"   => quote(lang || "und"),
          "DEFAULT"    => default ? "YES" : "NO",
          "AUTOSELECT" => autoselect ? "YES" : "NO",
          "URI"        => quote(url),
        })
      end

      @representations : Array(Representation)?
    end
  end
end
