require "../filter"

module FFMPEG
  module Filters
    # Returns a `SetDAR` filter (see `Filters::SetDAR`).
    #
    # The name mirrors the Ruby gem's public `Filters.set_dar` factory;
    # it is not an accessor.
    # ameba:disable Naming/AccessorMethodName
    def self.set_dar(dar : String | Int32 | Int64 | Float64 | Rational) : SetDAR
      SetDAR.new(dar)
    end

    # The SetDAR class uses the `setdar` filter to set the display
    # aspect ratio of a multimedia stream.
    class SetDAR < Filter
      # The target display aspect ratio.
      getter dar : String | Int32 | Int64 | Float64 | Rational

      def initialize(@dar : String | Int32 | Int64 | Float64 | Rational)
        super(:video, "setdar")
      end

      protected def format_kwargs : String
        @dar.to_s
      end
    end
  end
end
