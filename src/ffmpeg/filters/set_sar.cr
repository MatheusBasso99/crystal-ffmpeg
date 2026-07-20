require "../filter"

module FFMPEG
  module Filters
    # Returns a `SetSAR` filter (see `Filters::SetSAR`).
    #
    # The name mirrors the Ruby gem's public `Filters.set_sar` factory;
    # it is not an accessor.
    # ameba:disable Naming/AccessorMethodName
    def self.set_sar(sar : String | Int32 | Int64 | Float64 | Rational) : SetSAR
      SetSAR.new(sar)
    end

    # The SetSAR class uses the `setsar` filter to set the sample
    # aspect ratio of a multimedia stream.
    class SetSAR < Filter
      # The target sample aspect ratio.
      getter sar : String | Int32 | Int64 | Float64 | Rational

      def initialize(@sar : String | Int32 | Int64 | Float64 | Rational)
        super(:video, "setsar")
      end

      protected def format_kwargs : String
        @sar.to_s
      end
    end
  end
end
