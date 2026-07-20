require "./output"

module FFMPEG
  module Reporters
    # Represents a silence report from ffmpeg's `silencedetect` audio filter.
    class Silence < Output
      # Returns `false` — silence detection lines are not logged.
      def self.log? : Bool
        false
      end

      # Returns `true` if the line is a silence detection line.
      def self.match?(line : String) : Bool
        line.matches?(/^\[silencedetect @ \w+\]/)
      end

      # Returns the ID of the filter.
      def filter_id : String?
        output[/^\[silencedetect @ (\w+)\]/, 1]?
      end

      # Returns the start time of the silence, in seconds.
      def start : Float64?
        @start ||= output[/silence_start: (\d+(?:\.\d+)?)/, 1]?.try(&.to_f64?)
      end

      # Returns the end time of the silence, in seconds.
      #
      # NOTE: The Ruby gem calls this `#end`, which is a reserved keyword in Crystal.
      def end_time : Float64?
        @end_time ||= output[/silence_end: (\d+(?:\.\d+)?)/, 1]?.try(&.to_f64?)
      end

      # Returns the duration of the silence, in seconds.
      def duration : Float64?
        @duration ||= output[/silence_duration: (\d+(?:\.\d+)?)/, 1]?.try(&.to_f64?)
      end

      @start : Float64?
      @end_time : Float64?
      @duration : Float64?
    end
  end
end
