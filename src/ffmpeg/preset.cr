require "./command_args"
require "./metadata"

module FFMPEG
  # Represents a preset for a specific encoding configuration: a named,
  # reusable block of command-argument composition plus an output filename
  # template.
  #
  # ```
  # preset = FFMPEG::Preset.new(name: "Half fps", filename: "%<basename>s.mp4") do |args|
  #   args.frame_rate(15)
  # end
  # preset.transcode!(media, "output/video.mp4")
  # ```
  class Preset
    # The name of the preset, if any.
    getter name : String?

    # The metadata associated with the preset, if any.
    getter metadata : Metadata?

    @filename : String?
    @command_args_klass : (CommandArgs.class)?
    @compose_args : Proc(CommandArgs, Nil)?

    # Creates a preset. The *block* (or captured `&` block) composes the
    # command arguments for a given media (see `#args`); *command_args_klass*
    # selects the `FFMPEG::CommandArgs` subclass used for composition.
    def initialize(
      name : String? = nil,
      filename : String? = nil,
      metadata : Metadata? = nil,
      command_args_klass : CommandArgs.class = CommandArgs,
      block : Proc(CommandArgs, Nil)? = nil,
    )
      @name = name
      @filename = filename
      @metadata = metadata
      @command_args_klass = command_args_klass
      @compose_args = block
    end

    # :ditto:
    def self.new(
      name : String? = nil,
      filename : String? = nil,
      metadata : Metadata? = nil,
      command_args_klass : CommandArgs.class = CommandArgs,
      &block : CommandArgs ->
    )
      new(
        name: name,
        filename: filename,
        metadata: metadata,
        command_args_klass: command_args_klass,
        block: block
      )
    end

    # Returns the filename template rendered with the given key-value pairs
    # (Ruby `format`-style named references, e.g. `"%<basename>s.mp4"`),
    # or `nil` when the preset has no filename template.
    #
    # ```
    # preset = FFMPEG::Preset.new(filename: "%<basename>s.mp4")
    # preset.filename(basename: "video") # => "video.mp4"
    # ```
    def filename(**kwargs) : String?
      @filename.try { |template| template % kwargs }
    end

    # Returns the composed command arguments for the given media.
    def args(media : Media, context : RawCommandArgs::Context? = nil) : Array(String)
      klass = @command_args_klass || CommandArgs
      composed = klass.new(media, context: context)
      @compose_args.try(&.call(composed))
      composed.to_a
    end

    # Transcodes the media to the output path using this preset
    # (see `FFMPEG::Transcoder#process`).
    #
    # Yields reports from the ffmpeg command (see `FFMPEG::Reporters`).
    def transcode(
      media : Media | String | Path,
      output_path : String | Path,
      timeout : Seconds? = nil,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      Transcoder.new(presets: [self] of Preset, timeout: timeout).process(media, output_path, &block)
    end

    # :ditto:
    def transcode(media : Media | String | Path, output_path : String | Path, timeout : Seconds? = nil) : Transcoder::Status
      transcode(media, output_path, timeout) { |_report| }
    end

    # Transcodes the media to the output path using this preset, raising
    # `FFMPEG::ExitError` if the process did not finish successfully.
    def transcode!(
      media : Media | String | Path,
      output_path : String | Path,
      timeout : Seconds? = nil,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      transcode(media, output_path, timeout, &block).assert!
    end

    # :ditto:
    def transcode!(media : Media | String | Path, output_path : String | Path, timeout : Seconds? = nil) : Transcoder::Status
      transcode!(media, output_path, timeout) { |_report| }
    end
  end
end
