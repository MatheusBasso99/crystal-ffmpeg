require "./raw_command_args"
require "./media"

module FFMPEG
  # A helper class for composing command arguments for FFMPEG.
  # It provides a DSL for setting arguments based on media properties:
  # the rate-related DSL methods clamp their target values to the source
  # media, so an output is never up-rated beyond its input.
  #
  # ```
  # args = FFMPEG::CommandArgs.compose(media) do
  #   map media.video_mapping_id do
  #     video_codec_name "libx264"
  #     frame_rate 30
  #   end
  # end
  # args.to_s # => "-map v:0 -c:v libx264 -r 30"
  # ```
  class CommandArgs < RawCommandArgs
    # The standard frame rates a clamped frame rate snaps to.
    STANDARD_FRAME_RATES = [12, 24, 25, 30, 50, 60, 90, 120, 240]

    # The standard audio sample rates a clamped sample rate snaps to.
    STANDARD_AUDIO_SAMPLE_RATES = [
      8000, 11_025, 16_000, 22_050, 32_000, 44_100,
      48_000, 88_200, 96_000, 176_400, 192_000,
    ]

    # Composes a new instance of CommandArgs for the given media.
    # The block is executed with the new instance as the default receiver
    # (`with ... yield`), and also receives it as an argument.
    def self.compose(media : Media, context : Context? = nil, &) : self
      args = new(media, context: context)
      with args yield args
      args
    end

    # The media the arguments are composed for.
    getter media : Media

    def initialize(@media : Media, context : Context? = nil)
      super(context: context)
    end

    # Sets the frame rate, clamped to the source frame rate
    # (see `#adjusted_frame_rate`). A `nil` target is ignored.
    def frame_rate(target_value) : self
      return self if target_value.nil?

      super(adjusted_frame_rate(target_value))
    end

    # Sets the video bit rate, clamped to the source video bit rate
    # (see `#adjusted_video_bit_rate`). A `nil` target is ignored.
    def video_bit_rate(
      target_value,
      stream_id = nil,
      stream_type : String? = "v",
      stream_index : Int32 | String? = nil,
    ) : self
      return self if target_value.nil?

      super(
        adjusted_video_bit_rate(target_value),
        stream_id: stream_id,
        stream_type: stream_type,
        stream_index: stream_index
      )
    end

    # Sets the minimum video bit rate, clamped to the source video bit rate.
    # A `nil` target is ignored.
    def min_video_bit_rate(target_value) : self
      return self if target_value.nil?

      super(adjusted_video_bit_rate(target_value))
    end

    # Sets the maximum video bit rate, clamped to the source video bit rate.
    # A `nil` target is ignored.
    def max_video_bit_rate(target_value) : self
      return self if target_value.nil?

      super(adjusted_video_bit_rate(target_value))
    end

    # Sets the audio bit rate, clamped to the source audio bit rate
    # (see `#adjusted_audio_bit_rate`). A `nil` target is ignored.
    def audio_bit_rate(
      target_value,
      stream_id = nil,
      stream_type : String? = "a",
      stream_index : Int32 | String? = nil,
    ) : self
      return self if target_value.nil?

      super(
        adjusted_audio_bit_rate(target_value),
        stream_id: stream_id,
        stream_type: stream_type,
        stream_index: stream_index
      )
    end

    # Sets the audio sample rate, clamped to the source audio sample rate
    # (see `#adjusted_audio_sample_rate`). A `nil` target is ignored.
    def audio_sample_rate(target_value) : self
      return self if target_value.nil?

      super(adjusted_audio_sample_rate(target_value))
    end

    # Sets the number of audio channels, clamped to the source channel count
    # (see `#adjusted_audio_channels`). A `nil` target is ignored.
    def audio_channels(target_value) : self
      return self if target_value.nil?

      super(adjusted_audio_channels(target_value))
    end

    # Returns the target frame rate clamped to the source: when the source
    # frame rate is lower than the target, the standard frame rate closest
    # to the source is returned instead.
    def adjusted_frame_rate(target_value : Int | Float)
      rate = media.frame_rate
      return target_value if rate.nil?
      return target_value if rate <= 0
      return target_value if rate > target_value

      STANDARD_FRAME_RATES.min_by { |standard| (rate - standard).abs.to_f }
    end

    # Returns the minimum of the source video bit rate and the target value
    # as a kilobit string (e.g. `"128k"`). The target may be an `Int` in
    # bits per second or a `String` like `"128k"` or `"1M"`.
    def adjusted_video_bit_rate(target_value : Int | String) : String
      min_bit_rate(media.video_bit_rate, target_value)
    end

    # Returns the minimum of the source audio bit rate and the target value
    # as a kilobit string (e.g. `"128k"`). The target may be an `Int` in
    # bits per second or a `String` like `"128k"` or `"1M"`.
    def adjusted_audio_bit_rate(target_value : Int | String) : String
      min_bit_rate(media.audio_bit_rate, target_value)
    end

    # Returns the target audio sample rate clamped to the source: when the
    # source sample rate is lower than the target, the standard sample rate
    # closest to the source is returned instead.
    def adjusted_audio_sample_rate(target_value : Int)
      rate = media.audio_sample_rate
      return target_value if rate.nil?
      return target_value if rate <= 0
      return target_value if rate > target_value

      STANDARD_AUDIO_SAMPLE_RATES.min_by { |standard| (standard - rate).abs }
    end

    # Returns the target audio channel count clamped to the source channel count.
    def adjusted_audio_channels(target_value : Int)
      channels = media.audio_channels
      return target_value if channels.nil?
      return target_value if channels <= 0
      return target_value if channels > target_value

      channels
    end

    protected def composable_receiver : CommandArgs
      self
    end

    private def min_bit_rate(current : Int?, target : Int | String) : String
      rates = [] of Int64
      rates << current.to_i64 if current && current > 0

      case target
      in Int
        rates << target.to_i64 if target > 0
      in String
        match = target.match(/\A([1-9]\d*)([kM])\z/) ||
                raise ArgumentError.new("Unknown bit rate format #{target}, expected [1-9]\\d*[kM]")
        scale = match[2] == "k" ? 1_000 : 1_000_000
        rates << match[1].to_i64 * scale
      end

      minimum = rates.min? || 0_i64
      "#{(minimum / 1000.0).round.to_i}k"
    end
  end
end
