require "uri"
require "xml"

require "./segment_timeline"

module FFMPEG
  module DASH
    # Represents a Segment Template in a DASH manifest.
    class SegmentTemplate
      # The manifest this template belongs to.
      getter manifest : Manifest

      # The representation this template belongs to.
      getter representation : Representation

      # The underlying `<SegmentTemplate>` XML node.
      getter node : XML::Node

      def initialize(@representation : Representation, @node : XML::Node)
        @manifest = representation.manifest
      end

      # Returns the timescale of the segment template (units per second).
      def timescale : Int32?
        @node["timescale"]?.try(&.to_i32?)
      end

      # Returns the initialization segment format
      # (e.g. `"init-stream$RepresentationID$.m4s"`).
      def initialization : String?
        @node["initialization"]?
      end

      # Returns the formatted initialization segment filename.
      def initialization_filename : String?
        initialization.try { |template| format_filename(template, start_number) }
      end

      # Returns the media segment format
      # (e.g. `"chunk-stream$RepresentationID$-$Number%05d$.m4s"`).
      def media : String?
        @node["media"]?
      end

      # Returns the media segment filename for the given zero-based *index*
      # (segment numbering starts from `#start_number`).
      def media_filename(index : Int) : String?
        media.try { |template| format_filename(template, index + start_number) }
      end

      # Returns the start number of the segment template (defaults to 1).
      def start_number : Int32
        @node["startNumber"]?.try(&.to_i32?) || 1
      end

      # Returns the segment timeline associated with the segment template.
      def segment_timeline : SegmentTimeline?
        @node
          .xpath_node("./xmlns:SegmentTimeline", @manifest.xmlns)
          .try { |timeline| SegmentTimeline.new(self, timeline) }
      end

      # Sets an arbitrary query string on the initialization
      # and media segment URLs.
      def segment_query=(value : String?) : Nil
        return unless value

        {"initialization", "media"}.each do |attribute|
          next unless current = @node[attribute]?

          uri = URI.parse(current)
          uri.query = value
          @node[attribute] = uri.to_s
        end
      end

      # Returns the segment ranges of the segment timeline in seconds
      # (rounded to 5 decimal places), or `nil` without a timeline.
      def to_ranges : Array(Range(Float64, Float64))?
        timeline = segment_timeline
        return unless timeline

        scale = (timescale || 0).to_f64
        timeline.to_ranges.map do |range|
          (range.begin / scale).round(5)..(range.end / scale).round(5)
        end
      end

      private def format_filename(template : String, number : Int) : String
        template.gsub(/\$(RepresentationID|Number)(%\w+)?\$/) do |_string, match|
          value =
            case match[1]
            when "RepresentationID"
              @representation.id
            else
              number
            end

          if format = match[2]?
            format % value
          else
            value.to_s
          end
        end
      end
    end
  end
end
