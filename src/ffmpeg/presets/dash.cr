require "../preset"

module FFMPEG
  module Presets
    # Preset to encode DASH media files (segmented, with a MPD manifest).
    class DASH < Preset
      # The number of ffmpeg codec worker threads, if any.
      getter threads : Int32?

      # The duration of each segment in seconds.
      getter segment_duration : Int32

      # Creates a DASH preset. The *block* (or captured `&` block) composes
      # the output-specific command arguments.
      def initialize(
        name : String? = nil,
        filename : String? = nil,
        metadata : Metadata? = nil,
        threads : Int32? = FFMPEG.threads,
        segment_duration : Int32 = 4,
        block : Proc(CommandArgs, Nil)? = nil,
      )
        @threads = threads
        @segment_duration = segment_duration

        thread_count = threads
        target_segment_duration = segment_duration

        compose = Proc(CommandArgs, Nil).new do |args|
          args.arg("threads", thread_count) if thread_count
          args.format_name("dash")
          args.arg("use_template", 1).arg("use_timeline", 1)
          args.segment_duration(target_segment_duration)
          args.arg("avoid_negative_ts", "make_zero")

          args.muxing_flags("frag_keyframe+empty_moov+default_base_moof")
          args.arg("map_chapters", "-1")

          block.try(&.call(args))
          nil
        end

        super(name: name, filename: filename, metadata: metadata, block: compose)
      end

      # :ditto:
      def self.new(
        name : String? = nil,
        filename : String? = nil,
        metadata : Metadata? = nil,
        threads : Int32? = FFMPEG.threads,
        segment_duration : Int32 = 4,
        &block : CommandArgs ->
      )
        new(
          name: name,
          filename: filename,
          metadata: metadata,
          threads: threads,
          segment_duration: segment_duration,
          block: block
        )
      end
    end
  end
end
