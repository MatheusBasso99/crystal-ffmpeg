require "file_utils"

require "./media"
require "./metadata"
require "./transcoder"

module FFMPEG
  # The Remuxer class is responsible for remuxing multimedia files via
  # stream copy. It attempts a direct stream copy first, and if that fails
  # (e.g. due to corrupted timestamps), it falls back to extracting raw
  # Annex B streams and re-muxing them with a corrected frame rate.
  #
  # ```
  # remuxer = FFMPEG::Remuxer.new
  # status = remuxer.process("input.mp4", "output.mp4")
  # status.success? # => true
  # ```
  class Remuxer
    # The video codecs that support lossless Annex B bitstream extraction.
    ANNEXB_CODEC_NAMES = ["h264", "hevc"]

    # Creates a remuxer with an optional *name*, *metadata*, success
    # *checks* (see `FFMPEG::Transcoder::Check`) and a per-command
    # overall *timeout* in seconds.
    @timeout : Float64?

    def initialize(
      name : String? = nil,
      metadata : Metadata? = nil,
      checks : Array(Transcoder::Check) = [:exist?] of Transcoder::Check,
      timeout : Seconds? = nil,
    )
      @name = name
      @metadata = metadata
      @checks = checks
      @timeout = timeout.try(&.to_f64)
    end

    # Returns `true` if the media has a video codec that supports lossless
    # Annex B bitstream extraction (H.264 or H.265).
    def self.annexb?(media : Media) : Bool
      media.video? && ANNEXB_CODEC_NAMES.includes?(media.video_codec_name)
    end

    # Remuxes the media file to the given output path via stream copy.
    # If the initial stream copy fails and the video codec supports Annex B
    # extraction, it falls back to extracting the raw video stream and the
    # audio (as Matroska audio), re-muxing both with a detected frame rate,
    # and finally restoring the rotation tag via exiftool when available
    # (a failed exiftool run becomes a `Status#warn!` warning).
    #
    # Yields reports from the ffmpeg command (see `FFMPEG::Reporters`).
    def process(
      media : Media | String | Path,
      output_path : String | Path,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      input = media.is_a?(Media) ? media : Media.new(media, load: false)

      status = ffmpeg_copy(input, [output_path.to_s], &block)
      return status if status.success?
      return status unless Remuxer.annexb?(input)

      tmpdir = File.tempname("crystal-ffmpeg-remux")
      Dir.mkdir_p(tmpdir)

      begin
        annexb_extname = input.video_codec_name == "hevc" ? ".h265" : ".h264"
        annexb_path = File.join(tmpdir, "remux#{annexb_extname}")
        annexb_status = ffmpeg_copy(
          input,
          ["-map", "0:v:0"] + annexb_filter(input) + [annexb_path],
          &block
        )
        return annexb_status unless annexb_status.success?

        mka_path = File.join(tmpdir, "remux.mka")
        mka_status = ffmpeg_copy(input, ["-vn", mka_path], &block)
        return mka_status unless mka_status.success?

        video = annexb_status.media.first
        audio = mka_status.media.first
        frame_rate = detect_frame_rate(video, audio)

        status = ffmpeg_copy(
          [video, audio, input],
          ["-map", "0:v", "-map", "1:a", "-map_metadata", "2", output_path.to_s],
          inargs: ["-r", frame_rate.to_s],
          &block
        )
        return status unless status.success?
        return status unless FFMPEG.exiftool_binary

        _, exiftool_stderr, exiftool_status = FFMPEG.exiftool_capture3(
          "-overwrite_original",
          "-rotation=#{input.rotation}",
          output_path.to_s
        )
        unless exiftool_status.success?
          status.warn!(
            "ExifTool exited with non-zero status: #{exiftool_status.exit_code?}\n#{exiftool_stderr.strip}"
          )
        end

        status
      ensure
        FileUtils.rm_rf(tmpdir)
      end
    end

    # :ditto:
    def process(media : Media | String | Path, output_path : String | Path) : Transcoder::Status
      process(media, output_path) { |_report| }
    end

    # Remuxes the media file to the given output path via stream copy,
    # raising `FFMPEG::ExitError` if the remux fails.
    def process!(
      media : Media | String | Path,
      output_path : String | Path,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      process(media, output_path, &block).assert!
    end

    # :ditto:
    def process!(media : Media | String | Path, output_path : String | Path) : Transcoder::Status
      process!(media, output_path) { |_report| }
    end

    protected def ffmpeg_copy(
      media : Media | Array(Media),
      args : Array(String),
      inargs : Array(String) = [] of String,
      &block : Reporters::Output ->
    ) : Transcoder::Status
      inputs = media.is_a?(Array) ? media : [media]
      input_args = inputs.flat_map { |input| ["-i", input.path] }
      status = Transcoder::Status.new([args.last], checks: @checks)

      FFMPEG.ffmpeg_execute(
        inargs + input_args + ["-c", "copy"] + args,
        status: status,
        timeout: @timeout,
        &block
      )

      status
    end

    protected def annexb_filter(media : Media) : Array(String)
      ["-bsf:v", "#{media.video_codec_name}_mp4toannexb"]
    end

    # Detects the real frame rate of an extracted elementary video stream by
    # counting its packets and dividing by the audio duration.
    protected def detect_frame_rate(video : Media, audio : Media) : Int32
      stdout, _, _ = FFMPEG.ffprobe_capture3(
        "-v", "quiet",
        "-count_packets",
        "-select_streams", "v:0",
        "-show_entries", "stream=nb_read_packets",
        "-of", "csv=p=0",
        video.path
      )
      frame_count = stdout.strip.to_i64? || 0_i64

      stdout, _, _ = FFMPEG.ffprobe_capture3(
        "-v", "quiet",
        "-show_entries", "format=duration",
        "-of", "csv=p=0",
        audio.path
      )
      duration = stdout.strip.to_f64? || 0.0

      (frame_count / duration).round.to_i32
    end
  end
end
