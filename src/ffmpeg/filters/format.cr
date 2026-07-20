require "../filter"
require "../raw_command_args"

module FFMPEG
  # The Filters module provides factory methods for the shipped
  # `FFMPEG::Filter` subclasses.
  module Filters
    # Returns a `Format` filter (see `Filters::Format`).
    def self.format(
      pixel_formats : (String | Array(String))? = nil,
      color_spaces : (String | Array(String))? = nil,
      color_ranges : (String | Array(String))? = nil,
    ) : Format
      Format.new(pixel_formats: pixel_formats, color_spaces: color_spaces, color_ranges: color_ranges)
    end

    # The Format class uses the `format` filter to set the pixel format,
    # color space, and color range of a multimedia stream.
    class Format < Filter
      # The accepted pixel formats, if any.
      getter pixel_formats : (String | Array(String))?

      # The accepted color spaces, if any.
      getter color_spaces : (String | Array(String))?

      # The accepted color ranges, if any.
      getter color_ranges : (String | Array(String))?

      # Creates a `format` filter.
      #
      # Raises `ArgumentError` when none of the options are set.
      def initialize(
        @pixel_formats : (String | Array(String))? = nil,
        @color_spaces : (String | Array(String))? = nil,
        @color_ranges : (String | Array(String))? = nil,
      )
        if @pixel_formats.nil? && @color_spaces.nil? && @color_ranges.nil?
          raise ArgumentError.new("At least one of pixel_formats, color_spaces, or color_ranges must be set")
        end

        super(:video, "format")
      end

      protected def format_kwargs : String
        RawCommandArgs.format_kwargs({
          "pix_fmts"     => @pixel_formats,
          "color_spaces" => @color_spaces,
          "color_ranges" => @color_ranges,
        })
      end
    end
  end
end
