require "../filter"
require "../media"
require "../raw_command_args"

module FFMPEG
  module Filters
    # Returns a `Scale` filter (see `Filters::Scale`).
    def self.scale(
      width : Int32 | Int64 | Float64 | String? = nil,
      height : Int32 | Int64 | Float64 | String? = nil,
      algorithm : String? = nil,
      in_color_space : String? = nil,
      out_color_space : String? = nil,
      in_color_range : String? = nil,
      out_color_range : String? = nil,
      in_color_primaries : String? = nil,
      out_color_primaries : String? = nil,
      in_color_transfer : String? = nil,
      out_color_transfer : String? = nil,
      in_chroma_location : String? = nil,
      out_chroma_location : String? = nil,
      force_original_aspect_ratio : String? = nil,
      force_divisible_by : Int32? = nil,
    ) : Scale
      Scale.new(
        width: width,
        height: height,
        algorithm: algorithm,
        in_color_space: in_color_space,
        out_color_space: out_color_space,
        in_color_range: in_color_range,
        out_color_range: out_color_range,
        in_color_primaries: in_color_primaries,
        out_color_primaries: out_color_primaries,
        in_color_transfer: in_color_transfer,
        out_color_transfer: out_color_transfer,
        in_chroma_location: in_chroma_location,
        out_chroma_location: out_chroma_location,
        force_original_aspect_ratio: force_original_aspect_ratio,
        force_divisible_by: force_divisible_by
      )
    end

    # The Scale class uses the `scale` filter to resize a multimedia stream.
    class Scale < Filter
      # A dimension value: pass `NEAREST_DIMENSION` or
      # `NEAREST_EVEN_DIMENSION` to derive it from the aspect ratio.
      alias Dimension = Int32 | Int64 | Float64 | String?

      # Derives the dimension from the aspect ratio.
      NEAREST_DIMENSION = -1

      # Derives the nearest even dimension from the aspect ratio.
      NEAREST_EVEN_DIMENSION = -2

      # Returns a scale filter that fits the specified media within the
      # specified maximum width and height, keeping the original aspect
      # ratio (swapping the bounds when the media is rotated sideways).
      # Returns `nil` when neither bound is given.
      def self.contained(media : Media, max_width : Int32? = nil, max_height : Int32? = nil, **kwargs) : Scale?
        return unless max_width || max_height

        if media.rotated?
          width = max_height || NEAREST_EVEN_DIMENSION
          height = max_width || NEAREST_EVEN_DIMENSION
        else
          width = max_width || NEAREST_EVEN_DIMENSION
          height = max_height || NEAREST_EVEN_DIMENSION
        end

        if width.negative? || height.negative?
          new(**kwargs, width: width, height: height)
        elsif (ratio = media.display_aspect_ratio) && ratio > Rational.new(width, height)
          new(**kwargs, width: width, height: NEAREST_EVEN_DIMENSION)
        else
          new(**kwargs, width: NEAREST_EVEN_DIMENSION, height: height)
        end
      end

      # The target width, if any.
      getter width : Dimension

      # The target height, if any.
      getter height : Dimension

      # The scaling algorithm (`flags` option), if any.
      getter algorithm : String?

      # The input color space, if any.
      getter in_color_space : String?

      # The output color space, if any.
      getter out_color_space : String?

      # The input color range, if any.
      getter in_color_range : String?

      # The output color range, if any.
      getter out_color_range : String?

      # The input color primaries, if any.
      getter in_color_primaries : String?

      # The output color primaries, if any.
      getter out_color_primaries : String?

      # The input color transfer, if any.
      getter in_color_transfer : String?

      # The output color transfer, if any.
      getter out_color_transfer : String?

      # The input chroma location, if any.
      getter in_chroma_location : String?

      # The output chroma location, if any.
      getter out_chroma_location : String?

      # The `force_original_aspect_ratio` option, if any.
      getter force_original_aspect_ratio : String?

      # The `force_divisible_by` option, if any.
      getter force_divisible_by : Int32?

      def initialize(
        @width : Dimension = nil,
        @height : Dimension = nil,
        @algorithm : String? = nil,
        @in_color_space : String? = nil,
        @out_color_space : String? = nil,
        @in_color_range : String? = nil,
        @out_color_range : String? = nil,
        @in_color_primaries : String? = nil,
        @out_color_primaries : String? = nil,
        @in_color_transfer : String? = nil,
        @out_color_transfer : String? = nil,
        @in_chroma_location : String? = nil,
        @out_chroma_location : String? = nil,
        @force_original_aspect_ratio : String? = nil,
        @force_divisible_by : Int32? = nil,
      )
        super(:video, "scale")
      end

      protected def format_kwargs : String
        RawCommandArgs.format_kwargs({
          "w"                           => @width,
          "h"                           => @height,
          "flags"                       => @algorithm.try { |algorithm| [algorithm] },
          "in_color_matrix"             => @in_color_space,
          "out_color_matrix"            => @out_color_space,
          "in_range"                    => @in_color_range,
          "out_range"                   => @out_color_range,
          "in_primaries"                => @in_color_primaries,
          "out_primaries"               => @out_color_primaries,
          "in_transfer"                 => @in_color_transfer,
          "out_transfer"                => @out_color_transfer,
          "in_chroma_loc"               => @in_chroma_location,
          "out_chroma_loc"              => @out_chroma_location,
          "force_original_aspect_ratio" => @force_original_aspect_ratio,
          "force_divisible_by"          => @force_divisible_by,
        })
      end
    end
  end
end
