require "../filter"
require "../raw_command_args"

module FFMPEG
  module Filters
    # Returns a `SilenceDetect` filter (see `Filters::SilenceDetect`).
    def self.silence_detect(
      threshold : String | Int32 | Int64 | Float64? = nil,
      duration : Int32 | Int64 | Float64? = nil,
      mono : Bool? = nil,
    ) : SilenceDetect
      SilenceDetect.new(threshold: threshold, duration: duration, mono: mono)
    end

    # The SilenceDetect class uses the `silencedetect` filter to detect
    # silent parts in a multimedia stream (see `FFMPEG::Reporters::Silence`).
    class SilenceDetect < Filter
      # The noise threshold (`n` option), if any.
      getter threshold : String | Int32 | Int64 | Float64?

      # The minimum silence duration in seconds (`d` option), if any.
      getter duration : Int32 | Int64 | Float64?

      # Whether to process each channel separately (`m` option), if any.
      getter mono : Bool?

      def initialize(
        @threshold : String | Int32 | Int64 | Float64? = nil,
        @duration : Int32 | Int64 | Float64? = nil,
        @mono : Bool? = nil,
      )
        super(:audio, "silencedetect")
      end

      protected def format_kwargs : String
        RawCommandArgs.format_kwargs({
          "n" => @threshold,
          "d" => @duration,
          "m" => @mono,
        })
      end
    end
  end
end
