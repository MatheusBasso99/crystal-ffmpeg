require "./errors"
require "./filter"

module FFMPEG
  # A helper class for composing raw command arguments for FFMPEG.
  # It provides a DSL for setting arguments.
  #
  # Any method that is not part of the DSL is treated as a new argument to
  # add to the command arguments (mirroring the Ruby gem's `method_missing`
  # fall-through), so `use_timeline 1` becomes `-use_timeline 1`.
  #
  # ```
  # args = FFMPEG::RawCommandArgs.compose do
  #   video_codec_name "libx264"
  #   audio_codec_name "aac"
  # end
  # args.to_a # => ["-c:v", "libx264", "-c:a", "aac"]
  # ```
  class RawCommandArgs
    # A value stored in a composition `Context`.
    alias ContextValue = String | Int32 | Int64 | Float64 | Bool

    # Additional context for composing command arguments
    # (see `#context`), e.g. `{:attempts => 1, :retry => true}`.
    alias Context = Hash(Symbol, ContextValue)

    # Composes a new set of command arguments with the specified block.
    # The block is executed with the new set of command arguments as the
    # default receiver (`with ... yield`), and also receives it as an
    # argument for explicit-receiver calls.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_codec_name "libx264"
    #   audio_codec_name "aac"
    # end
    # args.to_s # => "-c:v libx264 -c:a aac"
    # ```
    def self.compose(context : Context? = nil, &) : self
      args = new(context: context)
      with args yield args
      args
    end

    # Formats the specified flags into a string.
    #
    # ```
    # FFMPEG::RawCommandArgs.format_flags(["fast", "superfast"]) # => "fast|superfast"
    # ```
    def self.format_flags(flags : Nil, separator : String = "|", escape : Bool = true) : String
      ""
    end

    # :ditto:
    def self.format_flags(flags : Array, separator : String = "|", escape : Bool = true) : String
      flags.join(separator) do |flag|
        escape ? escape_graph_component(flag.to_s) : flag.to_s
      end
    end

    # Formats the specified hash into `key=value` pairs for a ffmpeg command.
    # `nil` values are dropped and `Array` values are formatted as flags.
    #
    # ```
    # FFMPEG::RawCommandArgs.format_kwargs({"bit_rate" => "128k", "profile" => "high"})
    # # => "bit_rate=128k:profile=high"
    # ```
    def self.format_kwargs(kwargs : Nil, separator : String = ":", escape : Bool = true) : String
      ""
    end

    # :ditto:
    def self.format_kwargs(kwargs : Hash, separator : String = ":", escape : Bool = true) : String
      parts = [] of String
      kwargs.each do |key, value|
        case value
        when Nil
          next
        when Array
          parts << "#{key}=#{format_flags(value, escape: escape)}"
        else
          formatted = value.to_s
          formatted = escape_graph_component(formatted) if escape
          parts << "#{key}=#{formatted}"
        end
      end
      parts.join(separator)
    end

    # Quotes a filter-graph component when it contains characters that are
    # special in ffmpeg filter graphs, escaping backslashes and quotes.
    protected def self.escape_graph_component(value : String) : String
      return value unless value.matches?(/[\\'\[\]=:|;,]/)

      escaped = value.gsub(/[\\']/) { |character| "\\#{character}" }
      "'#{escaped}'"
    end

    def initialize(context : Context? = nil)
      @args = [] of String
      @context = context
    end

    # Returns the array representation of the command arguments.
    def to_a : Array(String)
      @args
    end

    # Writes the space-joined command arguments.
    def to_s(io : ::IO) : Nil
      @args.join(io, ' ')
    end

    # Adds a composable to the command arguments, executing its registered
    # blocks (see `FFMPEG::CommandArgs::Composable`).
    #
    # *only* and *except* filter the composable's blocks by name.
    #
    # NOTE: Composable blocks are media-aware; calling this on a plain
    # `RawCommandArgs` (rather than a `FFMPEG::CommandArgs`) raises
    # `FFMPEG::Error`.
    #
    # ```
    # args = FFMPEG::CommandArgs.compose(media) do
    #   use FFMPEG::CommandArgs::NetworkStreaming
    # end
    # ```
    def use(composable, only = nil, except = nil) : self
      only_names = normalize_names(only)
      except_names = normalize_names(except)

      composable.blocks.each do |block_name, block|
        next if !only_names.empty? && !only_names.includes?(block_name)
        next if !except_names.empty? && except_names.includes?(block_name)

        block.call(composable_receiver)
      end

      self
    end

    # Executes the block if the specified matcher matches the context the
    # arguments were composed with: a `Symbol` matches when the context has
    # that key; a `Hash` matches when every one of its entries is present in
    # the context. Without a context the block never runs.
    #
    # ```
    # args = FFMPEG::CommandArgs.compose(media, context: {:retry => true} of Symbol => FFMPEG::RawCommandArgs::ContextValue) do
    #   context(:retry) { video_codec_name "libx264" }
    # end
    # ```
    def context(matcher : Symbol, &) : self
      current = @context
      return self unless current && current.has_key?(matcher)

      with self yield
      self
    end

    # :ditto:
    def context(matcher : Context, &) : self
      current = @context
      return self unless current
      return self unless matcher.all? { |key, value| current[key]? == value }

      with self yield
      self
    end

    # Adds a new argument to the command arguments. A `Hash` value is
    # formatted with `.format_kwargs`, an `Array` value with `.format_flags`,
    # and `nil` produces a bare flag.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   arg "c:v", "libx264"
    # end
    # args.to_s # => "-c:v libx264"
    # ```
    def arg(name : String, value = nil) : self
      formatted =
        case value
        when Nil   then nil
        when Hash  then self.class.format_kwargs(value)
        when Array then self.class.format_flags(value)
        else            value.to_s
        end

      @args << "-#{name}"
      @args << formatted if formatted

      self
    end

    # Adds a new stream-specific argument to the command arguments.
    # *stream_id* is preferred over *stream_type* and *stream_index*.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   stream_arg "c", "libx264", stream_id: "v:0"
    # end
    # args.to_s # => "-c:v:0 libx264"
    # ```
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   stream_arg "c", "libx264", stream_type: "v", stream_index: 0
    # end
    # args.to_s # => "-c:v:0 libx264"
    # ```
    def stream_arg(
      name : String,
      value,
      stream_id = nil,
      stream_type : String? = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      if stream_id
        arg("#{name}:#{stream_id}", value)
      elsif stream_type && stream_index
        arg("#{name}:#{stream_type}:#{stream_index}", value)
      elsif stream_type
        arg("#{name}:#{stream_type}", value)
      elsif stream_index
        arg("#{name}:#{stream_index}", value)
      else
        arg(name, value)
      end
    end

    # Adds a new raw (verbatim) argument to the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   raw_arg "-vn"
    #   raw_arg "-an"
    # end
    # args.to_s # => "-vn -an"
    # ```
    def raw_arg(value) : self
      @args << value.to_s

      self
    end

    # Maps the specified stream ID to the output. If a block is given, it is
    # executed right after the `-map` argument is added, which allows adding
    # stream-specific arguments. A `nil` stream ID is ignored.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   map "v:0" do
    #     video_codec_name "libx264"
    #   end
    # end
    # args.to_s # => "-map v:0 -c:v libx264"
    # ```
    def map(stream_id, &) : self
      return self if stream_id.nil?

      arg("map", stream_id.to_s)
      with self yield
      self
    end

    # :ditto:
    def map(stream_id) : self
      return self if stream_id.nil?

      arg("map", stream_id.to_s)
      self
    end

    # Adds a new filter to the command arguments (see `#filters`).
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   filter FFMPEG::Filters.scale(width: -2, height: 1080)
    # end
    # args.to_s # => "-filter:v scale=w=-2:h=1080"
    # ```
    def filter(filter : Filter?, stream_id = nil, stream_index : Int32 | String? = nil) : self
      filters([filter], stream_id: stream_id, stream_index: stream_index)
    end

    # Adds multiple filters to the command arguments, chaining the filters
    # of each stream type into a single `-filter` argument.
    #
    # NOTE: Make sure not to mix video and audio filters when using
    # *stream_id* or *stream_index*.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   filters FFMPEG::Filters.scale(width: -2, height: 1080),
    #     FFMPEG::Filters.fps(24),
    #     FFMPEG::Filters.silence_detect
    # end
    # args.to_s # => "-filter:v scale=w=-2:h=1080,fps=24 -filter:a silencedetect"
    # ```
    def filters(*filters : Filter?, stream_id = nil, stream_index : Int32 | String? = nil) : self
      self.filters(filters.to_a, stream_id: stream_id, stream_index: stream_index)
    end

    # :ditto:
    def filters(filters : Array(Filter?) | Array(Filter), stream_id = nil, stream_index : Int32 | String? = nil) : self
      filters.compact.group_by(&.type).each do |type, group|
        stream_arg(
          "filter",
          Filter.join(group),
          stream_id: stream_id,
          stream_type: type.prefix,
          stream_index: stream_index
        )
      end

      self
    end

    # Adds a new bitstream filter to the command arguments (see `#bitstream_filters`).
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   bitstream_filter FFMPEG::Filter.new(:video, "h264_mp4toannexb")
    # end
    # args.to_s # => "-bsf:v h264_mp4toannexb"
    # ```
    def bitstream_filter(filter : Filter?, stream_id = nil, stream_index : Int32 | String? = nil) : self
      bitstream_filters([filter], stream_id: stream_id, stream_index: stream_index)
    end

    # Adds multiple bitstream filters to the command arguments, chaining the
    # filters of each stream type into a single `-bsf` argument.
    #
    # NOTE: Make sure not to mix video and audio filters when using
    # *stream_id* or *stream_index*.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   bitstream_filters FFMPEG::Filter.new(:video, "h264_mp4toannexb"),
    #     FFMPEG::Filter.new(:audio, "aac_adtstoasc")
    # end
    # args.to_s # => "-bsf:v h264_mp4toannexb -bsf:a aac_adtstoasc"
    # ```
    def bitstream_filters(*filters : Filter?, stream_id = nil, stream_index : Int32 | String? = nil) : self
      bitstream_filters(filters.to_a, stream_id: stream_id, stream_index: stream_index)
    end

    # :ditto:
    def bitstream_filters(
      filters : Array(Filter?) | Array(Filter),
      stream_id = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      filters.compact.group_by(&.type).each do |type, group|
        stream_arg(
          "bsf",
          Filter.join(group),
          stream_id: stream_id,
          stream_type: type.prefix,
          stream_index: stream_index
        )
      end

      self
    end

    # Adds a new filter complex to the command arguments.
    # `nil` entries are dropped.
    def filter_complex(*filters : Filter | String?) : self
      filter_complex(filters.to_a)
    end

    # :ditto:
    def filter_complex(filters : Enumerable(Filter | String?)) : self
      arg("filter_complex", filters.to_a.compact.join(';'))

      self
    end

    # Sets the output format in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   format_name "dash"
    # end
    # args.to_s # => "-f dash"
    # ```
    def format_name(value) : self
      arg("f", value)
    end

    # Adds muxing flags to the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   muxing_flags "+faststart+frag_keyframe"
    # end
    # args.to_s # => "-movflags +faststart+frag_keyframe"
    # ```
    def muxing_flags(value) : self
      arg("movflags", value)
    end

    # Sets the buffer size in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   buffer_size "64k"
    # end
    # args.to_s # => "-bufsize 64k"
    # ```
    def buffer_size(value) : self
      arg("bufsize", value)
    end

    # Sets the duration in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   duration 10
    # end
    # args.to_s # => "-t 10"
    # ```
    def duration(value) : self
      arg("t", value)
    end

    # Sets the segment duration (for adaptive streaming) in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   segment_duration 2
    # end
    # args.to_s # => "-seg_duration 2"
    # ```
    def segment_duration(value) : self
      arg("seg_duration", value)
    end

    # Sets a constant rate factor in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   constant_rate_factor 23, stream_id: "v:0"
    # end
    # args.to_s # => "-crf:v:0 23"
    # ```
    def constant_rate_factor(
      value,
      stream_id = nil,
      stream_type : String? = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("crf", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a video codec in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_codec_name "libx264"
    # end
    # args.to_s # => "-c:v libx264"
    # ```
    def video_codec_name(
      value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("c", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a video bit rate in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_bit_rate "128k"
    # end
    # args.to_s # => "-b:v 128k"
    # ```
    def video_bit_rate(
      value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("b", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a minimum video bit rate in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   min_video_bit_rate "128k"
    # end
    # args.to_s # => "-minrate 128k"
    # ```
    def min_video_bit_rate(value) : self
      arg("minrate", value)
    end

    # Sets a maximum video bit rate in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   max_video_bit_rate "128k"
    # end
    # args.to_s # => "-maxrate 128k"
    # ```
    def max_video_bit_rate(value) : self
      arg("maxrate", value)
    end

    # Sets a video preset in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_preset "fast"
    # end
    # args.to_s # => "-preset:v fast"
    # ```
    def video_preset(
      value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("preset", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a video profile in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_profile "high"
    # end
    # args.to_s # => "-profile:v high"
    # ```
    def video_profile(
      value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("profile", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a video quality in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_quality 2
    # end
    # args.to_s # => "-q:v 2"
    # ```
    def video_quality(
      value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("q", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets the video sync method in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   video_sync "cfr"
    # end
    # args.to_s # => "-vsync cfr"
    # ```
    def video_sync(value) : self
      arg("vsync", value)
    end

    # Sets a frame rate in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   frame_rate 30
    # end
    # args.to_s # => "-r 30"
    # ```
    def frame_rate(value) : self
      arg("r", value)
    end

    # Sets a pixel format in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   pixel_format "yuv420p"
    # end
    # args.to_s # => "-pix_fmt yuv420p"
    # ```
    def pixel_format(value) : self
      arg("pix_fmt", value)
    end

    # Sets a resolution in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   resolution "1920x1080"
    # end
    # args.to_s # => "-s 1920x1080"
    # ```
    def resolution(value) : self
      arg("s", value)
    end

    # Sets an aspect ratio in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   aspect_ratio "16:9"
    # end
    # args.to_s # => "-aspect:v 16:9"
    # ```
    def aspect_ratio(
      value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("aspect", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a forced keyframe expression in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   force_keyframes "expr:gte(t,n_forced*2)"
    # end
    # args.to_s # => "-force_key_frames expr:gte(t,n_forced*2)"
    # ```
    def force_keyframes(
      value,
      stream_id = nil,
      stream_type : String? = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("force_key_frames", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a minimum keyframe interval in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   min_keyframe_interval 48
    # end
    # args.to_s # => "-keyint_min 48"
    # ```
    def min_keyframe_interval(
      value,
      stream_id = nil,
      stream_type : String? = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("keyint_min", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a maximum keyframe interval in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   max_keyframe_interval 48
    # end
    # args.to_s # => "-g 48"
    # ```
    def max_keyframe_interval(
      value,
      stream_id = nil,
      stream_type : String? = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("g", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets a scene change threshold in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   scene_change_threshold 0
    # end
    # args.to_s # => "-sc_threshold 0"
    # ```
    def scene_change_threshold(
      value,
      stream_id = nil,
      stream_type : String? = nil,
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("sc_threshold", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets an audio codec in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_codec_name "aac"
    # end
    # args.to_s # => "-c:a aac"
    # ```
    def audio_codec_name(
      value,
      stream_id = nil,
      stream_type : String? = "a",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("c", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets an audio bit rate in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_bit_rate "128k"
    # end
    # args.to_s # => "-b:a 128k"
    # ```
    def audio_bit_rate(
      value,
      stream_id = nil,
      stream_type : String? = "a",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("b", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets an audio sample rate in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_sample_rate 44_100
    # end
    # args.to_s # => "-ar 44100"
    # ```
    def audio_sample_rate(value) : self
      arg("ar", value)
    end

    # Sets the number of audio channels in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_channels 2
    # end
    # args.to_s # => "-ac 2"
    # ```
    def audio_channels(value) : self
      arg("ac", value)
    end

    # Sets an audio preset in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_preset "aac_low"
    # end
    # args.to_s # => "-preset:a aac_low"
    # ```
    def audio_preset(
      value,
      stream_id = nil,
      stream_type : String? = "a",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("preset", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets an audio profile in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_profile "aac_low"
    # end
    # args.to_s # => "-profile:a aac_low"
    # ```
    def audio_profile(
      value,
      stream_id = nil,
      stream_type : String? = "a",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("profile", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets an audio quality in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_quality 2
    # end
    # args.to_s # => "-q:a 2"
    # ```
    def audio_quality(
      value,
      stream_id = nil,
      stream_type : String? = "a",
      stream_index : Int32 | String? = nil,
    ) : self
      stream_arg("q", value, stream_id: stream_id, stream_type: stream_type, stream_index: stream_index)
    end

    # Sets the audio sync method in the command arguments.
    #
    # ```
    # args = FFMPEG::RawCommandArgs.compose do
    #   audio_sync 1
    # end
    # args.to_s # => "-async 1"
    # ```
    def audio_sync(value) : self
      arg("async", value)
    end

    # Any unknown method call falls through to `#arg`, so `use_timeline 1`
    # becomes `-use_timeline 1` (mirroring the Ruby gem's `method_missing`).
    macro method_missing(call)
      {% if call.args.size == 0 %}
        arg({{ call.name.stringify }})
      {% elsif call.args.size == 1 %}
        arg({{ call.name.stringify }}, {{ call.args.first }})
      {% else %}
        {% raise "undefined method '#{call.name}' for #{@type} (the DSL fall-through accepts at most one argument)" %}
      {% end %}
    end

    # The receiver handed to composable blocks (see `#use`); only the
    # media-aware `FFMPEG::CommandArgs` subclass provides one.
    protected def composable_receiver : CommandArgs
      raise Error.new("Composables require media-aware FFMPEG::CommandArgs")
    end

    private def normalize_names(value) : Array(String)
      case value
      when Nil   then [] of String
      when Array then value.map(&.to_s)
      else            [value.to_s]
      end
    end
  end
end
