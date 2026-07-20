require "../filter"

module FFMPEG
  module Filters
    # Returns a `FPS` filter (see `Filters::FPS`).
    def self.fps(frame_rate : Int32 | Int64 | Float64 | Rational) : FPS
      FPS.new(frame_rate)
    end

    # The FPS class uses the `fps` filter to set the frame rate
    # of a multimedia stream.
    class FPS < Filter
      # The target frame rate.
      getter frame_rate : Int32 | Int64 | Float64 | Rational

      def initialize(@frame_rate : Int32 | Int64 | Float64 | Rational)
        super(:video, "fps")
      end

      protected def format_kwargs : String
        @frame_rate.to_s
      end
    end
  end
end
