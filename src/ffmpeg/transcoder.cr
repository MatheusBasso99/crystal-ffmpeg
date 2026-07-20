require "./command_args"
require "./media"
require "./metadata"
require "./preset"
require "./status"

module FFMPEG
  # The Transcoder class is responsible for transcoding multimedia files
  # via preset configurations. Multiple presets run in a **single** ffmpeg
  # command: each preset contributes its arguments and one output path.
  #
  # ```
  # transcoder = FFMPEG::Transcoder.new(
  #   presets: [FFMPEG::Presets.h264_360p, FFMPEG::Presets.aac_128k]
  # )
  # status = transcoder.process(media, "output/video.mp4") do |report|
  #   puts report
  # end
  # status.paths      # => ["output/video.360p.mp4", "output/video.m4a"]
  # status.success?   # => true
  # status.exitstatus # => 0
  # ```
  class Transcoder
    # A success check: either a `Symbol` naming a predicate of
    # `Transcoder::Status` (currently `:exist?`), or a proc receiving
    # the status.
    alias Check = Symbol | Proc(Status, Bool)

    # The Status class represents the status of a transcoding process.
    # It inherits all behavior from `FFMPEG::Status` and additionally
    # knows the output paths and the configured success checks.
    class Status < FFMPEG::Status
      # The output paths produced by the transcoding process.
      getter paths : Array(String)

      def initialize(@paths : Array(String), checks : Array(Check) = [:exist?] of Check)
        @checks = checks
        super()
      end

      # Returns `true` if the process exited with a zero exit status
      # **and** all configured checks passed.
      #
      # Raises `ArgumentError` for an unknown `Symbol` check.
      def success? : Bool
        return false unless super

        @checks.all? do |check|
          case check
          in Symbol
            case check
            when :exist? then exist?
            else
              raise ArgumentError.new("Unknown check #{check.inspect}, expected :exist? or a Proc")
            end
          in Proc(Status, Bool)
            check.call(self)
          end
        end
      end

      # Returns the media files associated with the transcoding process.
      def media(
        ffprobe_args : Enumerable(String) = [] of String,
        load : Bool = true,
        autoload : Bool = true,
      ) : Array(Media)
        @paths.map { |path| Media.new(path, ffprobe_args.to_a, load: load, autoload: autoload) }
      end

      # :ditto:
      def media(*ffprobe_args : String, load : Bool = true, autoload : Bool = true) : Array(Media)
        media(ffprobe_args.to_a, load: load, autoload: autoload)
      end

      # Returns `true` if all output paths exist.
      def exist? : Bool
        @paths.all? { |path| File.exists?(path) }
      end
    end

    # The name of the transcoder, if any.
    getter name : String?

    # The metadata associated with the transcoder, if any.
    getter metadata : Metadata?

    # The presets that run in the single ffmpeg command.
    getter presets : Array(Preset)

    # The reporter classes used to parse the ffmpeg output
    # (`nil` uses `FFMPEG.reporters`).
    getter reporters : Array(Reporters::Output.class)?

    # The success checks applied to each attempt's status.
    getter checks : Array(Check)

    # The number of times a failed run is retried.
    getter retries : Int32

    # The overall wall-clock cap in seconds for each ffmpeg run
    # (`nil` uses `FFMPEG.timeout`).
    getter timeout : Float64?

    # Creates a transcoder. The *compose_inargs* proc (or captured `&`
    # block) composes the input arguments placed before `-i`.
    def initialize(
      name : String? = nil,
      metadata : Metadata? = nil,
      presets : Array(Preset) = [] of Preset,
      reporters : Array(Reporters::Output.class)? = nil,
      checks : Array(Check) = [:exist?] of Check,
      retries : Int32 | Int64? = nil,
      timeout : Seconds? = nil,
      compose_inargs : Proc(CommandArgs, Nil)? = nil,
    )
      @name = name
      @metadata = metadata
      @presets = presets
      @reporters = reporters
      @checks = checks
      @retries = retries.try(&.abs.to_i32) || 0
      @timeout = timeout.try(&.to_f64)
      @compose_inargs = compose_inargs
    end

    # :ditto:
    def self.new(
      name : String? = nil,
      metadata : Metadata? = nil,
      presets : Array(Preset) = [] of Preset,
      reporters : Array(Reporters::Output.class)? = nil,
      checks : Array(Check) = [:exist?] of Check,
      retries : Int32 | Int64? = nil,
      timeout : Seconds? = nil,
      &compose_inargs : CommandArgs ->
    )
      new(
        name: name,
        metadata: metadata,
        presets: presets,
        reporters: reporters,
        checks: checks,
        retries: retries,
        timeout: timeout,
        compose_inargs: compose_inargs
      )
    end

    # Transcodes the media file using the preset configurations,
    # retrying up to `#retries` times on failure. Each attempt composes the
    # presets with a context of `{:attempts => n}` (plus `:retry => true`
    # on retries).
    #
    # Yields reports from the ffmpeg command (see `FFMPEG::Reporters`).
    def process(
      media : Media | String | Path,
      output_path : String | Path,
      &block : Reporters::Output ->
    ) : Status
      input = media.is_a?(Media) ? media : Media.new(media, load: false)
      status = nil.as(Status?)

      attempts = 0
      while attempts <= @retries
        context = RawCommandArgs::Context{:attempts => attempts}
        context[:retry] = true if attempts.positive?

        target = Path.new(output_path)
        output_dir = target.parent
        basename = target.stem
        extname = target.extension

        args = [] of String
        output_paths = [] of String
        @presets.each do |preset|
          filename = preset.filename(basename: basename, extname: extname)
          args.concat(preset.args(input, context: context))
          output = filename.nil? ? target.to_s : output_dir.join(filename).to_s
          args << output
          output_paths << output
        end

        inargs = CommandArgs.new(input, context: context)
        @compose_inargs.try(&.call(inargs))

        attempt = Status.new(output_paths, checks: @checks)
        input.ffmpeg_execute(
          args,
          inargs: inargs.to_a,
          status: attempt,
          reporters: @reporters,
          timeout: @timeout,
          &block
        )

        return attempt if attempt.success?

        status = attempt
        attempts += 1
      end

      status || raise Error.new("Transcoder produced no status")
    end

    # :ditto:
    def process(media : Media | String | Path, output_path : String | Path) : Status
      process(media, output_path) { |_report| }
    end

    # Transcodes the media file using the preset configurations, raising
    # `FFMPEG::ExitError` if the subprocess did not finish successfully.
    def process!(
      media : Media | String | Path,
      output_path : String | Path,
      &block : Reporters::Output ->
    ) : Status
      process(media, output_path, &block).assert!
    end

    # :ditto:
    def process!(media : Media | String | Path, output_path : String | Path) : Status
      process!(media, output_path) { |_report| }
    end
  end
end
