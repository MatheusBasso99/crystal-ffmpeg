require "./output"

module FFMPEG
  module Reporters
    # Represents the progress of an encoding operation
    # (the `frame=... fps=... time=...` lines ffmpeg emits on stderr).
    class Progress < Output
      # Returns `false` — progress lines are not logged.
      def self.log? : Bool
        false
      end

      # Returns `true` if the line is a progress line.
      def self.match?(line : String) : Bool
        line.matches?(/^\s*(?:size|time|frame)=/)
      end

      # Returns the current frame number.
      def frame : Int64?
        @frame ||= output[/^\s*frame=\s*(\d+)/, 1]?.try(&.to_i64?)
      end

      # Returns the current frame rate (frames processed per second).
      def fps : Float64?
        @fps ||= output[/\s*fps=\s*(\d+)/, 1]?.try(&.to_f64?)
      end

      # Returns the current size of the output file (e.g. `"128kB"`).
      def size : String?
        @size ||= output[/\s*size=\s*(\S+)/, 1]?
      end

      # Returns the current time within the media, in seconds.
      def time : Float64?
        @time ||= output.match(/time=(\d+):(\d+):(\d+.\d+)/).try do |match|
          (match[1].to_i64 * 3600) + (match[2].to_i64 * 60) + match[3].to_f64
        end
      end

      # Returns the current bit rate (e.g. `"1024.0kbits/s"`).
      def bit_rate : String?
        @bit_rate ||= output[/\s*bitrate=\s*(\S+)/, 1]?
      end

      # Returns the current processing speed relative to real time.
      def speed : Float64?
        @speed ||= output[/\s*speed=\s*(\d+(?:\.\d+)?)/, 1]?.try(&.to_f64?)
      end

      @frame : Int64?
      @fps : Float64?
      @size : String?
      @time : Float64?
      @bit_rate : String?
      @speed : Float64?
    end
  end
end
