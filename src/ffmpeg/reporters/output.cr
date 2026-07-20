module FFMPEG
  module Reporters
    # Represents a raw output line from ffmpeg.
    #
    # Subclasses override the class-level `.match?` / `.log?` predicates and
    # add parsing accessors; `FFMPEG.ffmpeg_execute` picks the first reporter
    # class whose `.match?` returns `true` for each line.
    class Output
      # Returns `true` — raw output lines are always logged.
      def self.log? : Bool
        true
      end

      # Returns `true` — this reporter matches every output line.
      def self.match?(line : String) : Bool
        true
      end

      # The raw output line from ffmpeg.
      getter output : String

      def initialize(@output : String)
      end

      # Writes the raw output line.
      def to_s(io : ::IO) : Nil
        io << @output
      end
    end
  end
end
