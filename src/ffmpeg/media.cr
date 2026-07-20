require "json"
require "uri"
require "file_utils"

require "./errors"
require "./extract"
require "./stream"

module FFMPEG
  # The Media class represents a multimedia file and provides methods
  # to inspect its metadata.
  # It accepts a local path or remote URL to a multimedia file as input.
  # It uses ffprobe to get the streams and format of the multimedia file.
  #
  # ```
  # media = FFMPEG::Media.new("/path/to/media.mp4")
  # media.video?         # => true
  # media.video_streams? # => true
  # media.audio?         # => false
  # media.audio_streams? # => true
  # media.local?         # => true
  # ```
  #
  # ```
  # media = FFMPEG::Media.new("https://example.com/media.mp4", load: false)
  # media.loaded? # => false
  # media.video?  # => true (loaded automatically)
  # media.loaded? # => true
  # media.remote? # => true
  # ```
  #
  # ```
  # media = FFMPEG::Media.new("/path/to/media.mp4", load: false, autoload: false)
  # media.loaded? # => false
  # media.video?  # => raises FFMPEG::Error, "Media not loaded"
  # media.load!
  # media.video? # => true
  # ```
  class Media
    private WEBM_CODEC_NAMES = Set{"vp8", "vp9", "av1", "opus", "vorbis"}

    # Format names that map directly to a file extension (see `#extname`).
    private SIMPLE_EXTNAMES = {
      /\Adash\b/           => ".mpd",
      /\bhls\b/            => ".m3u8",
      /\bmpegts(raw)?\b/   => ".ts",
      /\bmpeg(video\b|\z)/ => ".mpg",
      /\blive_flv\b/       => ".flv",
      /\bjpeg_pipe\b/      => ".jpg",
      /\bpng_pipe\b/       => ".png",
      /\bwebp_pipe\b/      => ".webp",
      /\btiff_pipe\b/      => ".tiff",
      /\bbmp_pipe\b/       => ".bmp",
    }

    # MP4 major brands that map directly to a file extension (see `#extname`).
    private BRAND_EXTNAMES = {
      /\Aqt\b/i      => ".mov",
      /\Am4a\b/i     => ".m4a",
      /\Am4v\b/i     => ".m4v",
      /\Am4s\b/i     => ".m4s",
      /\A3g2/i       => ".3g2",
      /\A3gp/i       => ".3gp",
      /\Af4v\b/i     => ".f4v",
      /\Af4p\b/i     => ".f4p",
      /\Af4a\b/i     => ".f4a",
      /\Af4b\b/i     => ".f4b",
      /\Aavi[fs]\b/i => ".avif",
    }

    # Raised if media metadata cannot be loaded.
    class LoadError < Error
      # The raw ffprobe standard output that failed to load.
      getter output : String

      def initialize(message : String, @output : String)
        super(message)
      end
    end

    private record Data,
      size : Int64,
      metadata : JSON::Any,
      streams : Array(Stream),
      tags : JSON::Any?,
      format_name : String,
      format_long_name : String?,
      start_time : Float64,
      bit_rate : Int64,
      duration : Float64,
      valid : Bool,
      codec_names : Set(String),
      video_streams : Array(Stream),
      audio_streams : Array(Stream),
      default_video_stream : Stream?,
      default_audio_stream : Stream?

    # The local path or remote URL of the multimedia file.
    getter path : String

    @data : Data?
    @remote : Bool?

    # Creates a media object for the given local path or remote URL.
    #
    # Additional *ffprobe_args* are appended to the ffprobe invocation used
    # to load the metadata. When *load* is `true` the metadata is loaded
    # immediately; otherwise it is loaded on first attribute access when
    # *autoload* is `true`, or must be loaded explicitly via `#load!`.
    def initialize(
      path : String | Path | URI,
      ffprobe_args : Enumerable(String) = [] of String,
      load : Bool = true,
      autoload : Bool = true,
    )
      @path = path.to_s
      @ffprobe_args = ffprobe_args.to_a
      @autoload = autoload
      @mutex = Mutex.new
      load! if load
    end

    # :ditto:
    def self.new(path : String | Path | URI, *ffprobe_args : String, load : Bool = true, autoload : Bool = true)
      new(path, ffprobe_args.to_a, load: load, autoload: autoload)
    end

    # Loads the metadata of the multimedia file via ffprobe (only once;
    # subsequent calls are no-ops). Returns `true` when loaded.
    #
    # Raises `FFMPEG::Media::LoadError` when ffprobe reports an error or
    # produces unparsable output, and `FFMPEG::TimeoutError` when ffprobe
    # hangs beyond `FFMPEG.io_timeout` (e.g. on a corrupted file).
    def load! : Bool
      @mutex.synchronize do
        return true if @data

        stdout, stderr, _ = FFMPEG.ffprobe_capture3(
          ["-i", @path, "-print_format", "json",
           "-show_format", "-show_streams", "-show_error"] + @ffprobe_args
        )

        metadata =
          begin
            JSON.parse(stdout)
          rescue ex : JSON::ParseException
            raise LoadError.new(ex.message.to_s.capitalize, stdout)
          end

        if error = Extract.value(metadata, "error")
          message = error["string"]?.try(&.to_s).to_s
          raise LoadError.new("#{message.capitalize} (code #{error["code"]?})", stdout)
        end

        format = Extract.value(metadata, "format")
        streams = (Extract.value(metadata, "streams").try(&.as_a?) || [] of JSON::Any)
          .map { |stream| Stream.new(stream, stderr) }
        video_streams = streams.select(&.video?)
        audio_streams = streams.select(&.audio?)

        @data = Data.new(
          size: Extract.int64?(format, "size") || 0_i64,
          metadata: metadata,
          streams: streams,
          tags: format.try { |value| Extract.value(value, "tags") },
          format_name: Extract.string?(format, "format_name") || "",
          format_long_name: Extract.string?(format, "format_long_name"),
          start_time: Extract.float64?(format, "start_time") || 0.0,
          bit_rate: Extract.int64?(format, "bit_rate") || 0_i64,
          duration: Extract.float64?(format, "duration") || 0.0,
          valid: streams.any?(&.supported?),
          codec_names: streams.compact_map(&.codec_name).to_set,
          video_streams: video_streams,
          audio_streams: audio_streams,
          default_video_stream: video_streams.find(&.default?) || video_streams.first?,
          default_audio_stream: audio_streams.find(&.default?) || audio_streams.first?
        )
      end

      true
    end

    # Whether the media metadata has been loaded.
    def loaded? : Bool
      !@data.nil?
    end

    # Whether the media is on a remote (http/https) URL.
    def remote? : Bool
      remote = @remote
      return remote unless remote.nil?

      @remote = compute_remote?
    end

    # Whether the media is at a local path.
    def local? : Bool
      !remote?
    end

    # The raw ffprobe metadata of the media.
    def metadata : JSON::Any
      data.metadata
    end

    # The size of the media file in bytes.
    def size : Int64
      data.size
    end

    # All streams of the media.
    def streams : Array(Stream)
      data.streams
    end

    # The container format tags of the media, if any.
    def tags : JSON::Any?
      data.tags
    end

    # The container format name (e.g. `"mov,mp4,m4a,3gp,3g2,mj2"`).
    def format_name : String
      data.format_name
    end

    # The descriptive container format name (e.g. `"QuickTime / MOV"`), if any.
    def format_long_name : String?
      data.format_long_name
    end

    # The start time of the media in seconds.
    def start_time : Float64
      data.start_time
    end

    # The overall bit rate of the media in bits per second.
    def bit_rate : Int64
      data.bit_rate
    end

    # The duration of the media in seconds.
    def duration : Float64
      data.duration
    end

    # Whether the media is valid (at least one stream is supported).
    def valid? : Bool
      data.valid
    end

    # Whether the media contains any of the specified codec names.
    def include_codec_name?(*names : String) : Bool
      include_codec_name?(names)
    end

    # :ditto:
    def include_codec_name?(names : Enumerable(String)) : Bool
      names.any? { |name| codec_names.includes?(name) }
    end

    # The set of all codec names used in the media's streams.
    def codec_names : Set(String)
      data.codec_names
    end

    # The major brand of the media container (the `ftyp` box), if any.
    def major_brand : String?
      tags.try(&.as_h?).try(&.["major_brand"]?).try(&.to_s.strip)
    end

    # The file extension that best represents this media's container format.
    #
    # ```
    # media.extname # => ".mp4", ".mkv", ".webm", ".ts", ".m3u8", ...
    # ```
    def extname : String
      name = format_name
      SIMPLE_EXTNAMES.each do |pattern, simple|
        return simple if name.matches?(pattern)
      end

      case name
      when /\basf\b/       then asf_extname
      when /\b(mov|mp4)\b/ then mov_or_mp4_extname
      when /\bmatroska\b/  then matroska_extname
      when /\bogg\b/       then ogg_extname
      else
        parts = name.split(',')
        muxer = parts.find { |part| FFMPEG.muxers.includes?(part) } || parts.first
        ".#{muxer}"
      end
    end

    # All video streams of the media.
    def video_streams : Array(Stream)
      data.video_streams
    end

    # Whether the media has video streams.
    def video_streams? : Bool
      !video_streams.empty?
    end

    # Whether the media has a video stream (excluding attached pictures).
    def video? : Bool
      video_streams.any? { |stream| !stream.attached_pic? }
    end

    # The default video stream, if any.
    def default_video_stream : Stream?
      data.default_video_stream
    end

    # Whether the media is HDR (High Dynamic Range).
    def hdr? : Bool
      stream = default_video_stream
      return false unless stream

      stream.color_primaries == "bt2020" &&
        stream.color_space == "bt2020nc" &&
        stream.color_transfer.in?("smpte2084", "arib-std-b67")
    end

    # Whether the media is rotated sideways (based on the default video stream).
    def rotated? : Bool
      default_video_stream.try(&.rotated?) || false
    end

    # Whether the media is portrait (based on the default video stream).
    def portrait? : Bool
      default_video_stream.try(&.portrait?) || false
    end

    # Whether the media is landscape (based on the default video stream).
    def landscape? : Bool
      default_video_stream.try(&.landscape?) || false
    end

    # The rotation-corrected width of the default video stream, if any.
    def width : Int32?
      default_video_stream.try(&.width)
    end

    # The raw (unrotated) width of the default video stream, if any.
    def raw_width : Int32?
      default_video_stream.try(&.raw_width)
    end

    # The rotation-corrected height of the default video stream, if any.
    def height : Int32?
      default_video_stream.try(&.height)
    end

    # The raw (unrotated) height of the default video stream, if any.
    def raw_height : Int32?
      default_video_stream.try(&.raw_height)
    end

    # The rotation of the default video stream in degrees, if any.
    def rotation : Int32?
      default_video_stream.try(&.rotation)
    end

    # The resolution of the default video stream, if any.
    def resolution : String?
      default_video_stream.try(&.resolution)
    end

    # The display aspect ratio of the default video stream, if any.
    def display_aspect_ratio : Rational?
      default_video_stream.try(&.display_aspect_ratio)
    end

    # The raw display aspect ratio of the default video stream, if any.
    def raw_display_aspect_ratio : String?
      default_video_stream.try(&.raw_display_aspect_ratio)
    end

    # The sample aspect ratio of the default video stream, if any.
    def sample_aspect_ratio : Rational?
      default_video_stream.try(&.sample_aspect_ratio)
    end

    # The raw sample aspect ratio of the default video stream, if any.
    def raw_sample_aspect_ratio : String?
      default_video_stream.try(&.raw_sample_aspect_ratio)
    end

    # The pixel format of the default video stream, if any.
    def pixel_format : String?
      default_video_stream.try(&.pixel_format)
    end

    # The color range of the default video stream, if any.
    def color_range : String?
      default_video_stream.try(&.color_range)
    end

    # The color space of the default video stream, if any.
    def color_space : String?
      default_video_stream.try(&.color_space)
    end

    # The color primaries of the default video stream, if any.
    def color_primaries : String?
      default_video_stream.try(&.color_primaries)
    end

    # The color transfer of the default video stream, if any.
    def color_transfer : String?
      default_video_stream.try(&.color_transfer)
    end

    # The frame rate (`avg_frame_rate`) of the default video stream, if any.
    def frame_rate : Rational?
      default_video_stream.try(&.frame_rate)
    end

    # The base frame rate (`r_frame_rate`) of the default video stream, if any.
    def base_frame_rate : Rational?
      default_video_stream.try(&.base_frame_rate)
    end

    # The number of frames of the default video stream, if any.
    def frames : Int64?
      default_video_stream.try(&.frames)
    end

    # Whether the default video stream is constant frame rate (CFR), if any.
    def cfr? : Bool?
      default_video_stream.try(&.cfr?)
    end

    # Whether the default video stream is variable frame rate (VFR), if any.
    def vfr? : Bool?
      default_video_stream.try(&.vfr?)
    end

    # The index of the default video stream, if any.
    def video_index : Int32?
      default_video_stream.try(&.index)
    end

    # The mapping index of the default video stream among the video streams,
    # if any (can be used as an output option for ffmpeg).
    def video_mapping_index : Int32?
      if stream = default_video_stream
        video_streams.index(stream)
      end
    end

    # The mapping ID of the default video stream, if any
    # (e.g. `"v:0"`, usable as `-map v:0`).
    def video_mapping_id : String?
      video_mapping_index.try { |index| "v:#{index}" }
    end

    # The profile of the default video stream, if any.
    def video_profile : String?
      default_video_stream.try(&.profile)
    end

    # The codec name of the default video stream, if any.
    def video_codec_name : String?
      default_video_stream.try(&.codec_name)
    end

    # The bit rate of the default video stream, if any.
    def video_bit_rate : Int64?
      default_video_stream.try(&.bit_rate)
    end

    # The overview of the default video stream, if any.
    def video_overview : String?
      default_video_stream.try(&.overview)
    end

    # The tags of the default video stream, if any.
    def video_tags : JSON::Any?
      default_video_stream.try(&.tags)
    end

    # All audio streams of the media.
    def audio_streams : Array(Stream)
      data.audio_streams
    end

    # Whether the media has audio streams.
    def audio_streams? : Bool
      !audio_streams.empty?
    end

    # Whether the media only contains audio streams
    # and optional attached pictures.
    def audio? : Bool
      audio_streams? && video_streams.all?(&.attached_pic?)
    end

    # Whether the media is silent (no audio streams).
    def silent? : Bool
      !audio_streams?
    end

    # The default audio stream, if any.
    def default_audio_stream : Stream?
      data.default_audio_stream
    end

    # The index of the default audio stream, if any.
    def audio_index : Int32?
      default_audio_stream.try(&.index)
    end

    # The mapping index of the default audio stream among the audio streams,
    # if any (can be used as an output option for ffmpeg).
    def audio_mapping_index : Int32?
      if stream = default_audio_stream
        audio_streams.index(stream)
      end
    end

    # The mapping ID of the default audio stream, if any
    # (e.g. `"a:0"`, usable as `-map a:0`).
    def audio_mapping_id : String?
      audio_mapping_index.try { |index| "a:#{index}" }
    end

    # The profile of the default audio stream, if any.
    def audio_profile : String?
      default_audio_stream.try(&.profile)
    end

    # The codec name of the default audio stream, if any.
    def audio_codec_name : String?
      default_audio_stream.try(&.codec_name)
    end

    # The bit rate of the default audio stream, if any.
    def audio_bit_rate : Int64?
      default_audio_stream.try(&.bit_rate)
    end

    # The number of channels of the default audio stream, if any.
    def audio_channels : Int32?
      default_audio_stream.try(&.channels)
    end

    # The channel layout of the default audio stream, if any.
    def audio_channel_layout : String?
      default_audio_stream.try(&.channel_layout)
    end

    # The sample rate of the default audio stream, if any.
    def audio_sample_rate : Int32?
      default_audio_stream.try(&.sample_rate)
    end

    # The overview of the default audio stream, if any.
    def audio_overview : String?
      default_audio_stream.try(&.overview)
    end

    # The tags of the default audio stream, if any.
    def audio_tags : JSON::Any?
      default_audio_stream.try(&.tags)
    end

    # Remuxes the media file to the given output path via stream copy
    # (see `FFMPEG::Remuxer`). When *output_path* is `nil`, the file is
    # remuxed in place through a temporary directory (local media only).
    #
    # Yields reports from the ffmpeg command (see `FFMPEG::Reporters`).
    def remux(
      output_path : String | Path? = nil,
      timeout : Seconds? = nil,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      if output_path
        return Remuxer.new(timeout: timeout).process(self, output_path.to_s, &block)
      end

      raise ArgumentError.new("Cannot remux remote media in place") if remote?

      tmpdir = File.tempname("crystal-ffmpeg-remux")
      Dir.mkdir_p(tmpdir)

      begin
        tmp_path = File.join(tmpdir, "#{File.basename(@path, File.extname(@path))}#{extname}")
        status = Remuxer.new(timeout: timeout).process(self, tmp_path, &block)

        if status.success?
          FileUtils.mv(tmp_path, @path)
          status.paths.map! { @path }
          if @data
            @data = nil
            load!
          end
        end

        status
      ensure
        FileUtils.rm_rf(tmpdir)
      end
    end

    # :ditto:
    def remux(output_path : String | Path? = nil, timeout : Seconds? = nil) : Transcoder::Status
      remux(output_path, timeout) { |_report| }
    end

    # Remuxes the media file via stream copy, raising `FFMPEG::ExitError`
    # if the remux fails (see `#remux`).
    def remux!(
      output_path : String | Path? = nil,
      timeout : Seconds? = nil,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      remux(output_path, timeout, &block).assert!
    end

    # :ditto:
    def remux!(output_path : String | Path? = nil, timeout : Seconds? = nil) : Transcoder::Status
      remux!(output_path, timeout) { |_report| }
    end

    # Executes a ffmpeg command with the media as input.
    # *inargs* are inserted before the `-i` input argument.
    #
    # Yields reports from the ffmpeg command (see `FFMPEG::Reporters`).
    def ffmpeg_execute(
      args : Enumerable(String),
      inargs : Enumerable(String) = [] of String,
      status : Status? = nil,
      reporters : Array(Reporters::Output.class)? = nil,
      timeout : Seconds? = nil,
      &block : Reporters::Output ->
    ) : Status
      FFMPEG.ffmpeg_execute(inargs.to_a + ["-i", path] + args.to_a, status, reporters, timeout, &block)
    end

    # :ditto:
    def ffmpeg_execute(
      args : Enumerable(String),
      inargs : Enumerable(String) = [] of String,
      status : Status? = nil,
      reporters : Array(Reporters::Output.class)? = nil,
      timeout : Seconds? = nil,
    ) : Status
      ffmpeg_execute(args, inargs, status, reporters, timeout) { |_report| }
    end

    # :ditto:
    def ffmpeg_execute(*args : String) : Status
      ffmpeg_execute(args.to_a)
    end

    # Executes a ffmpeg command with the media as input and raises
    # `FFMPEG::ExitError` if the subprocess did not finish successfully.
    def ffmpeg_execute!(
      args : Enumerable(String),
      inargs : Enumerable(String) = [] of String,
      status : Status? = nil,
      reporters : Array(Reporters::Output.class)? = nil,
      timeout : Seconds? = nil,
      &block : Reporters::Output ->
    ) : Status
      ffmpeg_execute(args, inargs, status, reporters, timeout, &block).assert!
    end

    # :ditto:
    def ffmpeg_execute!(
      args : Enumerable(String),
      inargs : Enumerable(String) = [] of String,
      status : Status? = nil,
      reporters : Array(Reporters::Output.class)? = nil,
      timeout : Seconds? = nil,
    ) : Status
      ffmpeg_execute(args, inargs, status, reporters, timeout).assert!
    end

    # :ditto:
    def ffmpeg_execute!(*args : String) : Status
      ffmpeg_execute!(args.to_a)
    end

    private def compute_remote? : Bool
      scheme = URI.parse(@path).scheme.try(&.downcase)
      scheme == "http" || scheme == "https"
    rescue URI::Error
      false
    end

    private def data : Data
      if data = @data
        return data
      end

      raise Error.new("Media not loaded") unless @autoload

      load!
      @data || raise Error.new("Media not loaded")
    end

    private def asf_extname : String
      if video?
        ".wmv"
      elsif audio?
        ".wma"
      else
        ".asf"
      end
    end

    private def mov_or_mp4_extname : String
      brand = major_brand
      return ".mov" if brand.nil?

      BRAND_EXTNAMES.each do |pattern, extension|
        return extension if brand.matches?(pattern)
      end

      include_codec_name?("h263", "amr_nb") ? ".3gp" : ".mp4"
    end

    private def matroska_extname : String
      relevant = streams.select(&.av?).reject(&.attached_pic?)
      webm = relevant.all? do |stream|
        if codec = stream.codec_name
          WEBM_CODEC_NAMES.includes?(codec)
        else
          false
        end
      end
      webm ? ".webm" : ".mkv"
    end

    private def ogg_extname : String
      if video_streams?
        ".ogv"
      elsif include_codec_name?("opus")
        ".opus"
      elsif include_codec_name?("speex")
        ".spx"
      else
        ".ogg"
      end
    end
  end
end
