require "./rational"

module FFMPEG
  # The Filter class represents a ffmpeg filter that can be applied to a stream.
  #
  # ```
  # filter = FFMPEG::Filter.new(:video, "scale", w: -2, h: 720)
  # filter.to_s # => "scale=w=-2:h=720"
  # filter.with_input_link("0:v").with_output_link("v0").to_s
  # # => "[0:v]scale=w=-2:h=720[v0]"
  # ```
  #
  # NOTE: This is a class (not a struct) because the shipped filters in
  # `FFMPEG::Filters` subclass it and override `#format_kwargs`.
  class Filter
    # The kind of stream a filter applies to.
    enum Type
      Video
      Audio

      # The single-letter stream specifier (`"v"` or `"a"`).
      def prefix : String
        video? ? "v" : "a"
      end
    end

    # A single filter option value.
    alias FlagValue = String | Int32 | Int64 | Float64 | Bool | Rational

    # A filter option value: a single flag value, a list of flag values,
    # or `nil` (dropped).
    alias KwargValue = (FlagValue | Array(FlagValue))?

    # Joins the filters together into a filter chain that can be applied to
    # a stream. `nil` entries are dropped.
    #
    # ```
    # FFMPEG::Filter.join(scale, nil, fps) # => "scale=w=-2:h=720,fps=30"
    # ```
    def self.join(*filters : Filter?) : String
      join(filters.to_a)
    end

    # :ditto:
    def self.join(filters : Enumerable(Filter?)) : String
      filters.to_a.compact.join(',')
    end

    # The type of the filter (`:video` or `:audio`).
    getter type : Type

    # The name of the filter (e.g. `"scale"`, `"volume"`).
    getter name : String

    # The keyword options of the filter, if any.
    getter kwargs : Hash(String, KwargValue)?

    # The input links of the filter (e.g. `["0:v"]`).
    getter input_links : Array(String)

    # The output links of the filter (e.g. `["v0"]`).
    getter output_links : Array(String)

    # Creates a filter of the given *type* and *name* with keyword options.
    #
    # ```
    # FFMPEG::Filter.new(:video, "scale", w: -2, h: 720)
    # ```
    def self.new(type : Type, name : String, **kwargs)
      options = {} of String => KwargValue
      kwargs.each do |key, value|
        next if value.nil?

        options[key.to_s] =
          if value.is_a?(Array)
            value.map { |item| item.as(FlagValue) }
          else
            value.as(FlagValue)
          end
      end
      new(type, name, options.empty? ? nil : options)
    end

    # Creates a filter of the given *type* and *name* with an optional
    # pre-built options hash.
    def initialize(@type : Type, @name : String, @kwargs : Hash(String, KwargValue)? = nil)
      @input_links = [] of String
      @output_links = [] of String
    end

    # Clones the filter, copying its input and output link lists.
    def clone : self
      copy = dup
      copy.input_links = @input_links.dup
      copy.output_links = @output_links.dup
      copy
    end

    # Converts the filter to its ffmpeg string representation.
    def to_s(io : ::IO) : Nil
      @input_links.each { |link| io << '[' << link << ']' }
      formatted = format_kwargs
      io << @name
      io << '=' << formatted unless formatted.empty?
      @output_links.each { |link| io << '[' << link << ']' }
    end

    # Clones the filter with the specified input links,
    # replacing any existing input links.
    #
    # ```
    # FFMPEG::Filters.silence_detect.with_input_links("0:a:0").to_s
    # # => "[0:a:0]silencedetect"
    # ```
    def with_input_links(*stream_ids : String) : Filter
      clone.with_input_links!(*stream_ids)
    end

    # Sets the specified input links on the filter,
    # replacing any existing input links.
    def with_input_links!(*stream_ids : String) : self
      @input_links = [] of String
      stream_ids.each { |stream_id| with_input_link!(stream_id) }
      self
    end

    # Clones the filter with the specified input link added
    # to the existing input links.
    #
    # ```
    # FFMPEG::Filters.silence_detect.with_input_link("0:a:0").to_s
    # # => "[0:a:0]silencedetect"
    # ```
    def with_input_link(stream_id : String) : Filter
      clone.with_input_link!(stream_id)
    end

    # Adds the specified input link to the filter.
    def with_input_link!(stream_id : String) : self
      @input_links << stream_id
      self
    end

    # Clones the filter with the specified output links,
    # replacing any existing output links.
    #
    # ```
    # FFMPEG::Filters.silence_detect.with_output_links("a0", "a1").to_s
    # # => "silencedetect[a0][a1]"
    # ```
    def with_output_links(*stream_ids : String) : Filter
      clone.with_output_links!(*stream_ids)
    end

    # Sets the specified output links on the filter,
    # replacing any existing output links.
    def with_output_links!(*stream_ids : String) : self
      @output_links = [] of String
      stream_ids.each { |stream_id| with_output_link!(stream_id) }
      self
    end

    # Clones the filter with the specified output link added
    # to the existing output links.
    #
    # ```
    # FFMPEG::Filters.silence_detect.with_output_link("a0").to_s
    # # => "silencedetect[a0]"
    # ```
    def with_output_link(stream_id : String) : Filter
      clone.with_output_link!(stream_id)
    end

    # Adds the specified output link to the filter.
    def with_output_link!(stream_id : String) : self
      @output_links << stream_id
      self
    end

    protected def input_links=(@input_links : Array(String))
    end

    protected def output_links=(@output_links : Array(String))
    end

    # Formats the filter options into the `key=value:key=value` string
    # that follows the filter name. Subclasses override this to provide
    # their own options.
    protected def format_kwargs : String
      RawCommandArgs.format_kwargs(@kwargs)
    end
  end
end
