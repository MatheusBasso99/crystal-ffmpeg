require "json"

require "./extract"
require "./rational"

module FFMPEG
  # The Stream class represents a multimedia stream in a file,
  # parsed from one entry of ffprobe's `-show_streams` JSON output.
  class Stream
    # The tolerance used to distinguish constant from variable frame rates
    # when comparing `#base_frame_rate` against `#frame_rate`.
    VFR_TOLERANCE = 0.01

    # The raw ffprobe metadata for this stream.
    getter metadata : JSON::Any

    # The format-specific stream ID (e.g. `"0x1"`), if any.
    getter id : String?

    # The index of the stream within its container.
    getter index : Int32

    # The codec profile (e.g. `"High"`), if any.
    getter profile : String?

    # The stream tags, if any.
    getter tags : JSON::Any?

    # The codec name (e.g. `"h264"`), if any.
    getter codec_name : String?

    # The descriptive codec name, if any.
    getter codec_long_name : String?

    # The codec tag (e.g. `"0x31637661"`), if any.
    getter codec_tag : String?

    # The codec tag string (e.g. `"avc1"`), if any.
    getter codec_tag_string : String?

    # The codec type (`"video"`, `"audio"`, `"subtitle"`, ...), if any.
    getter codec_type : String?

    # The unrotated width of the stream in pixels, if any.
    getter raw_width : Int32?

    # The unrotated height of the stream in pixels, if any.
    getter raw_height : Int32?

    # The coded width of the stream in pixels, if any.
    getter coded_width : Int32?

    # The coded height of the stream in pixels, if any.
    getter coded_height : Int32?

    # The sample aspect ratio as reported by ffprobe (e.g. `"1:1"`), if any.
    getter raw_sample_aspect_ratio : String?

    # The display aspect ratio as reported by ffprobe (e.g. `"16:9"`), if any.
    getter raw_display_aspect_ratio : String?

    # The rotation in degrees (0, 90, 180 or 270), derived from the `rotate`
    # tag or the display matrix side data, if any.
    getter rotation : Int32?

    # The pixel format (e.g. `"yuv420p"`), if any.
    getter pixel_format : String?

    # The color range (e.g. `"tv"`, `"pc"`), if any.
    getter color_range : String?

    # The color space (e.g. `"bt709"`), if any.
    getter color_space : String?

    # The color primaries (e.g. `"bt709"`), if any.
    getter color_primaries : String?

    # The color transfer (e.g. `"smpte2084"`), if any.
    getter color_transfer : String?

    # The field order (e.g. `"progressive"`), if any.
    getter field_order : String?

    # The average frame rate (`avg_frame_rate`), if any.
    getter frame_rate : Rational?

    # The base frame rate (`r_frame_rate`), if any.
    getter base_frame_rate : Rational?

    # The audio sample rate in Hz (0 when not reported).
    getter sample_rate : Int32

    # The audio sample format (e.g. `"fltp"`), if any.
    getter sample_fmt : String?

    # The number of audio channels, if any.
    getter channels : Int32?

    # The audio channel layout (e.g. `"stereo"`), if any.
    getter channel_layout : String?

    # The start time in seconds (0.0 when not reported).
    getter start_time : Float64

    # The bit rate in bits per second (0 when not reported).
    getter bit_rate : Int64

    # The duration in seconds (0.0 when not reported).
    getter duration : Float64

    # The number of frames (0 when not reported).
    getter frames : Int64

    # A human-readable one-line description of the stream, if it is
    # an audio or video stream.
    getter overview : String?

    # Creates a stream from one entry of ffprobe's `-show_streams` JSON
    # output. The ffprobe *stderr* is scanned for `Unsupported codec`
    # messages targeting this stream's index (see `#supported?`).
    def initialize(@metadata : JSON::Any, stderr : String = "")
      @id = Extract.string?(metadata, "id")
      @index = Extract.int32?(metadata, "index") || 0
      @profile = Extract.string?(metadata, "profile")
      @tags = Extract.value(metadata, "tags")

      @codec_name = Extract.string?(metadata, "codec_name")
      @codec_long_name = Extract.string?(metadata, "codec_long_name")
      @codec_tag = Extract.string?(metadata, "codec_tag")
      @codec_tag_string = Extract.string?(metadata, "codec_tag_string")
      @codec_type = Extract.string?(metadata, "codec_type")

      @raw_width = Extract.int32?(metadata, "width")
      @raw_height = Extract.int32?(metadata, "height")
      @coded_width = Extract.int32?(metadata, "coded_width")
      @coded_height = Extract.int32?(metadata, "coded_height")
      @raw_sample_aspect_ratio = Extract.string?(metadata, "sample_aspect_ratio")
      @raw_display_aspect_ratio = Extract.string?(metadata, "display_aspect_ratio")
      @rotation = Stream.rotation_of(metadata)

      @pixel_format = Extract.string?(metadata, "pix_fmt")
      @color_range = Extract.string?(metadata, "color_range")
      @color_space = Extract.string?(metadata, "color_space")
      @color_primaries = Extract.string?(metadata, "color_primaries")
      @color_transfer = Extract.string?(metadata, "color_transfer")
      @field_order = Extract.string?(metadata, "field_order")

      @base_frame_rate = Extract.string?(metadata, "r_frame_rate").try { |value| Rational.parse?(value) }
      @frame_rate = Extract.string?(metadata, "avg_frame_rate").try { |value| Rational.parse?(value) }

      @sample_rate = Extract.int32?(metadata, "sample_rate") || 0
      @sample_fmt = Extract.string?(metadata, "sample_fmt")
      @channels = Extract.int32?(metadata, "channels")
      @channel_layout = Extract.string?(metadata, "channel_layout")

      @start_time = Extract.float64?(metadata, "start_time") || 0.0
      @bit_rate = Extract.int64?(metadata, "bit_rate") || 0_i64
      @duration = Extract.float64?(metadata, "duration") || 0.0
      @frames = Extract.int64?(metadata, "nb_frames") || 0_i64

      @supported = !stderr.matches?(
        /(?m)^Unsupported codec with id (\d+) for input stream #{Regex.escape(@index.to_s)}$/
      )
      @overview = build_overview
    end

    # Whether the stream's codec is supported by the ffprobe binary.
    def supported? : Bool
      @supported
    end

    # Whether the stream's codec is unsupported by the ffprobe binary.
    def unsupported? : Bool
      !supported?
    end

    # Whether the stream is a video stream.
    def video? : Bool
      codec_type == "video"
    end

    # Whether the stream is an audio stream.
    def audio? : Bool
      codec_type == "audio"
    end

    # Whether the stream is an audio or video stream.
    def av? : Bool
      video? || audio?
    end

    # Whether the stream is marked as default.
    def default? : Bool
      metadata.dig?("disposition", "default").try(&.as_i64?) == 1
    end

    # Whether the stream is marked as an attached picture
    # (e.g. embedded cover art).
    def attached_pic? : Bool
      metadata.dig?("disposition", "attached_pic").try(&.as_i64?) == 1
    end

    # Whether the stream is rotated sideways (90° or 270°), as determined
    # by the value of a rotation tag or display matrix side data.
    def rotated? : Bool
      if rotation = @rotation
        !(rotation % 180).zero?
      else
        false
      end
    end

    # Whether the stream is portrait
    # (its rotation-corrected width is smaller than its height).
    def portrait? : Bool
      width = self.width
      height = self.height
      return false unless width && height
      return true if width < height

      width == height && rotated?
    end

    # Whether the stream is landscape
    # (its rotation-corrected width is larger than its height).
    def landscape? : Bool
      width = self.width
      height = self.height
      return false unless width && height
      return true if width > height

      width == height && !rotated?
    end

    # The width of the stream.
    # If the stream is rotated sideways, the raw height is returned instead.
    def width : Int32?
      rotated? ? @raw_height : @raw_width
    end

    # The height of the stream.
    # If the stream is rotated sideways, the raw width is returned instead.
    def height : Int32?
      rotated? ? @raw_width : @raw_height
    end

    # The rotation-corrected resolution of the stream,
    # as a `"WIDTHxHEIGHT"` string.
    def resolution : String?
      width = self.width
      height = self.height
      return unless width && height

      "#{width}x#{height}"
    end

    # The calculated display aspect ratio of the stream, derived from the
    # reported display aspect ratio or the width and height. If neither is
    # available, `nil` is returned. If the stream is rotated sideways,
    # the inverted aspect ratio is returned.
    def display_aspect_ratio : Rational?
      if ratio = calculate_aspect_ratio(@raw_display_aspect_ratio)
        return ratio
      end

      width = self.width
      height = self.height
      return if width.nil? || height.nil? || height.zero?

      Rational.new(width, height)
    end

    # The calculated sample (pixel) aspect ratio of the stream, derived from
    # the reported sample aspect ratio, defaulting to `1/1`. If the stream is
    # rotated sideways, the inverted aspect ratio is returned.
    def sample_aspect_ratio : Rational
      calculate_aspect_ratio(@raw_sample_aspect_ratio) || Rational.new(1)
    end

    # Whether the stream is constant frame rate (CFR).
    def cfr? : Bool
      video? && !vfr?
    end

    # Whether the stream is variable frame rate (VFR), i.e. its average frame
    # rate deviates from its base frame rate by more than `VFR_TOLERANCE`.
    def vfr? : Bool
      return false unless video?

      base = base_frame_rate
      average = frame_rate
      return false if base.nil? || average.nil? || average.zero?

      ((base - average) / average).abs > VFR_TOLERANCE
    end

    protected def calculate_aspect_ratio(source : String?) : Rational?
      return if source.nil?

      parts = source.split(':')
      width = parts[0]?.try(&.to_i64?) || 0_i64
      height = parts[1]?.try(&.to_i64?) || 0_i64
      return if width.zero? || height.zero?

      rotated? ? Rational.new(height, width) : Rational.new(width, height)
    end

    # Derives the rotation in degrees from the `rotate` tag, or from the
    # display matrix side data (whose rotation is counter-clockwise and
    # possibly negative, hence the normalization).
    protected def self.rotation_of(metadata : JSON::Any) : Int32?
      if rotate = metadata.dig?("tags", "rotate")
        return (rotate.as_i64? || rotate.as_s?.try(&.to_i64?) || 0_i64).to_i32
      end

      side_data = Extract.value(metadata, "side_data_list").try(&.as_a?)
      return unless side_data

      display_matrix = side_data.find do |data|
        Extract.string?(data, "side_data_type").try(&.matches?(/display matrix/i)) || false
      end
      rotation = Extract.int64?(display_matrix, "rotation")
      return unless rotation

      rotation += 180 unless (rotation % 180).zero?
      rotation.abs.to_i32
    end

    private def build_overview : String?
      if video?
        "#{codec_name} " \
        "(#{profile}) " \
        "(#{codec_tag_string} / #{codec_tag}), " \
        "#{pixel_format}" \
        "(#{color_range || "unknown"}, " \
        "#{color_space || "unknown"}/#{color_transfer || "unknown"}/#{color_primaries || "unknown"}, " \
        "#{field_order || "unknown"}), " \
        "#{resolution} " \
        "[SAR #{raw_sample_aspect_ratio} DAR #{raw_display_aspect_ratio}]"
      elsif audio?
        "#{codec_name} " \
        "(#{codec_tag_string} / #{codec_tag}), " \
        "#{sample_rate} Hz, " \
        "#{channel_layout}, " \
        "#{sample_fmt}, " \
        "#{bit_rate} bit/s"
      end
    end
  end
end
