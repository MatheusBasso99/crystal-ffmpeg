require "xml"

module FFMPEG
  module DASH
    # Represents a Segment Timeline in a DASH manifest.
    class SegmentTimeline
      # The manifest this timeline belongs to.
      getter manifest : Manifest

      # The segment template this timeline belongs to.
      getter segment_template : SegmentTemplate

      # The underlying `<SegmentTimeline>` XML node.
      getter node : XML::Node

      def initialize(@segment_template : SegmentTemplate, @node : XML::Node)
        @manifest = segment_template.manifest
      end

      # Returns the segment ranges of the timeline in timescale units,
      # expanding the `r` (repeat) attributes of the `<S>` elements.
      def to_ranges : Array(Range(Int64, Int64))
        time = 0_i64
        ranges = [] of Range(Int64, Int64)

        @node.xpath_nodes("./xmlns:S", @manifest.xmlns).each do |segment|
          time = segment["t"]?.try(&.to_i64?) || time
          duration = segment["d"]?.try(&.to_i64?) || 0_i64
          repeat = segment["r"]?.try(&.to_i64?) || 0_i64

          (repeat + 1).times do
            ranges << (time..(time + duration))
            time += duration
          end
        end

        ranges
      end
    end
  end
end
