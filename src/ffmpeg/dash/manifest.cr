require "xml"

require "./adaptation_set"

module FFMPEG
  # The DASH module handles MPEG-DASH (MPD) manifests: parsing, mutation
  # (base URLs, segment queries) and conversion to XML or HLS playlists.
  module DASH
    # The default MPD document namespace.
    XMLNS = "urn:mpeg:dash:schema:mpd:2011"

    # Represents a DASH manifest (MPD) document.
    class Manifest
      # Parses a DASH manifest document and returns a `Manifest`.
      def self.parse(document : String) : Manifest
        new(XML.parse(document, XML::ParserOptions.default | XML::ParserOptions::NOBLANKS))
      end

      # The underlying XML document.
      getter document : XML::Document

      # The namespace bindings used for XPath queries against the document
      # (`xmlns:` is bound to the document's default namespace).
      getter xmlns : Hash(String, String)

      def initialize(@document : XML::Document)
        @xmlns = {
          "xmlns" => @document.root.try(&.namespace).try(&.href) || XMLNS,
        }
        @mpd = @document.xpath_node("/xmlns:MPD", @xmlns)
      end

      # Returns the type of the MPD (e.g. `"static"`, `"dynamic"`).
      def type : String?
        @mpd.try(&.["type"]?)
      end

      # Returns `true` if the MPD is a VOD (Video on Demand) manifest.
      def vod? : Bool
        type != "dynamic"
      end

      # Returns the adaptation sets of the MPD's first period.
      def adaptation_sets : Array(AdaptationSet)
        @adaptation_sets ||=
          if mpd = @mpd
            mpd
              .xpath_nodes("./xmlns:Period[1]/xmlns:AdaptationSet", @xmlns)
              .map { |node| AdaptationSet.new(self, node) }
          else
            [] of AdaptationSet
          end
      end

      # Sets the base URL for all adaptation sets.
      def base_url=(value : String?) : Nil
        adaptation_sets.each(&.base_url=(value))
      end

      # Sets the segment query for all adaptation sets.
      def segment_query=(value : String?) : Nil
        adaptation_sets.each(&.segment_query=(value))
      end

      # Returns the MPD as a formatted XML string.
      def to_xml : String
        @document.to_xml
      end

      # Returns the MPD as an M3U8 (HLS master playlist) string.
      #
      # NOTE: Currently only audio and video representations are supported,
      # and only the first adaptation set of each content type is included.
      #
      # See https://datatracker.ietf.org/doc/html/rfc8216
      def to_m3u8 : String
        m3u8 = ["#EXTM3U", "#EXT-X-VERSION:6"]

        sets = adaptation_sets
          .reject(&.representations.empty?)
          .select(&.content_type.in?("audio", "video"))
          .uniq!(&.content_type)
          .sort_by! { |set| set.content_type || "" }

        # Add the EXT-X-MEDIA tag for the audio adaptation set only if there
        # are both audio and video adaptation sets present.
        if sets.size > 1
          if track = sets.first.to_m3u8mt(group_id: "audio")
            m3u8 << track
          end
        end

        # Add the EXT-X-STREAM-INF tag for each audio or video representation.
        sets.last?.try do |set|
          set.representations.each do |representation|
            if info = representation.to_m3u8si(audio_group_id: sets.size > 1 ? "audio" : nil)
              m3u8 << info
            end
          end
        end

        m3u8.join('\n')
      end

      @mpd : XML::Node?
      @adaptation_sets : Array(AdaptationSet)?
    end
  end
end
