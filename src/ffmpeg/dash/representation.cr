require "uri"
require "xml"

require "./hls_class_methods"
require "./segment_template"
require "./xml_support"

module FFMPEG
  module DASH
    # Represents a Representation in a DASH manifest.
    class Representation
      include HLSClassMethods

      # The manifest this representation belongs to.
      getter manifest : Manifest

      # The adaptation set this representation belongs to.
      getter adaptation_set : AdaptationSet

      # The underlying `<Representation>` XML node.
      getter node : XML::Node

      def initialize(@adaptation_set : AdaptationSet, @node : XML::Node)
        @manifest = adaptation_set.manifest
      end

      # Returns the ID of the representation.
      def id : Int32?
        @node["id"]?.try(&.to_i32?)
      end

      # Returns the MIME type of the representation (e.g. `"video/mp4"`).
      def mime_type : String?
        @node["mimeType"]?
      end

      # Returns the codecs used in the representation (e.g. `"avc1.640028"`).
      def codecs : String?
        @node["codecs"]?
      end

      # Returns the bandwidth of the representation in bits per second.
      def bandwidth : Int64?
        @node["bandwidth"]?.try(&.to_i64?)
      end

      # Returns the pixel aspect ratio of the representation (e.g. `"1:1"`).
      def sar : String?
        @node["sar"]?
      end

      # Returns the width of the representation in pixels.
      def width : Int32?
        @node["width"]?.try(&.to_i32?)
      end

      # Returns the height of the representation in pixels.
      def height : Int32?
        @node["height"]?.try(&.to_i32?)
      end

      # Returns the resolution of the representation
      # as a `"WIDTHxHEIGHT"` string.
      def resolution : String?
        width = self.width
        height = self.height
        return unless width && height

        "#{width}x#{height}"
      end

      # Returns the segment template associated with the representation.
      def segment_template : SegmentTemplate?
        @node
          .xpath_node("./xmlns:SegmentTemplate", @manifest.xmlns)
          .try { |template| SegmentTemplate.new(self, template) }
      end

      # Returns the base URL of the representation, if any.
      def base_url : String?
        @node.xpath_node("./xmlns:BaseURL", @manifest.xmlns).try(&.content)
      end

      # Sets the base URL for the representation, replacing any existing
      # `<BaseURL>` elements (`nil` only removes them). The new element is
      # inserted in schema order (before `SegmentTemplate` and friends).
      def base_url=(value : String?) : Nil
        @node.xpath_nodes("./xmlns:BaseURL", @manifest.xmlns).each(&.unlink)
        return unless value

        sibling = @node.children.find do |child|
          child.element? && child.name.compare("BaseURL", case_insensitive: true) > 0
        end

        if sibling
          XMLSupport.prepend_element_before(@node, sibling, "BaseURL", value)
        else
          XMLSupport.append_element(@node, "BaseURL", value)
        end
      end

      # Sets the segment query for the segment template of the representation.
      def segment_query=(value : String?) : Nil
        segment_template.try(&.segment_query=(value))
      end

      # Returns the segment ranges of the representation in seconds,
      # or `nil` without a segment timeline.
      def to_ranges : Array(Range(Float64, Float64))?
        segment_template.try(&.to_ranges)
      end

      # Returns the representation as an M3U8 (HLS) media playlist.
      # Returns `nil` for non-audio/video representations or without a
      # segment template.
      #
      # NOTE: Currently only audio and video representations are supported.
      #
      # See https://datatracker.ietf.org/doc/html/rfc8216
      def to_m3u8 : String?
        return unless @adaptation_set.content_type.in?("audio", "video")

        template = segment_template
        return unless template

        lines = ["#EXTM3U", "#EXT-X-VERSION:6"]
        lines << m3u8t("EXT-X-PLAYLIST-TYPE", ["VOD"]) if @manifest.vod?
        lines << m3u8t("EXT-X-MAP", {"URI" => quote(url(template.initialization_filename))})

        target_duration = 0.0
        (to_ranges || [] of Range(Float64, Float64)).each_with_index do |range, index|
          filename = template.media_filename(index)
          duration = (range.end - range.begin).round(5)
          target_duration = duration if duration > target_duration

          lines << m3u8t("EXTINF", [duration, ""] of Float64 | String)
          lines << url(filename).to_s
        end

        result = [] of String
        result.concat(lines[0..1])
        result << m3u8t("EXT-X-TARGETDURATION", [target_duration.ceil.to_i])
        result.concat(lines[2..])
        result << "#EXT-X-ENDLIST" if @manifest.vod?
        result.join('\n')
      end

      # Returns the representation as an M3U8 (HLS) `EXT-X-STREAM-INF`
      # entry followed by its playlist URL. Returns `nil` for
      # non-audio/video representations.
      #
      # See https://datatracker.ietf.org/doc/html/rfc8216
      def to_m3u8si(audio_group_id : String? = nil, video_group_id : String? = nil) : String?
        return unless @adaptation_set.content_type.in?("audio", "video")

        stream_url = "stream#{id}.m3u8"
        if base = base_url
          stream_url = URI.parse(base).resolve(stream_url).to_s
        end

        info = m3u8t("EXT-X-STREAM-INF", {
          "BANDWIDTH"  => bandwidth.try(&.to_s),
          "CODECS"     => quote(codecs),
          "RESOLUTION" => resolution,
          "AUDIO"      => quote(audio_group_id),
          "VIDEO"      => quote(video_group_id),
        })
        "#{info}\n#{stream_url}"
      end

      private def url(filename : String?) : String?
        base = base_url
        return filename unless base
        return if filename.nil?

        URI.parse(base).resolve(filename).to_s
      end
    end
  end
end
