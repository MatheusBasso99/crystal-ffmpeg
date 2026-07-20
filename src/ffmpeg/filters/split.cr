require "../filter"

module FFMPEG
  module Filters
    # Returns a `Split` filter (see `Filters::Split`).
    def self.split(output_count : Int32? = nil) : Split
      Split.new(output_count)
    end

    # The Split class uses the `split` filter to split a multimedia stream
    # into multiple outputs.
    class Split < Filter
      # The number of outputs, if any (ffmpeg defaults to 2).
      getter output_count : Int32?

      def initialize(@output_count : Int32? = nil)
        super(:video, "split")
      end

      protected def format_kwargs : String
        @output_count.to_s
      end
    end
  end
end
