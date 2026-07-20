require "./format"

module FFMPEG
  module Filters
    # Returns a `Grayscale` filter (see `Filters::Grayscale`).
    def self.grayscale : Grayscale
      Grayscale.new
    end

    # The Grayscale class uses the `format` filter to convert
    # a multimedia stream to grayscale.
    class Grayscale < Format
      def initialize
        super(pixel_formats: "gray")
      end
    end
  end
end
