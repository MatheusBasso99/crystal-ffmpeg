require "../preset"

module FFMPEG
  # The Presets module provides factories for the shipped presets:
  # `.h264_144p` through `.h264_4k`, `.aac_128k` / `.aac_192k` / `.aac_320k`,
  # and their DASH variants under `Presets::DASH`.
  module Presets
    {% for rate in [128, 192, 320] %}
      # Returns an `AAC` preset producing {{ rate }}k AAC audio.
      def self.aac_{{ rate }}k(
        name : String? = "AAC {{ rate }}k",
        filename : String? = "%<basename>s.m4a",
        metadata : Metadata? = nil,
        threads : Int32? = FFMPEG.threads,
        audio_sample_rate : Int32 = 48_000,
        audio_channels : Int32? = 2,
      ) : AAC
        AAC.new(
          name: name,
          filename: filename,
          metadata: metadata,
          threads: threads,
          audio_sample_rate: audio_sample_rate,
          audio_channels: audio_channels,
          audio_bit_rate: "{{ rate }}k"
        )
      end

      # :ditto:
      def self.aac_{{ rate }}k(
        name : String? = "AAC {{ rate }}k",
        filename : String? = "%<basename>s.m4a",
        metadata : Metadata? = nil,
        threads : Int32? = FFMPEG.threads,
        audio_sample_rate : Int32 = 48_000,
        audio_channels : Int32? = 2,
        &block : CommandArgs ->
      ) : AAC
        AAC.new(
          name: name,
          filename: filename,
          metadata: metadata,
          threads: threads,
          audio_sample_rate: audio_sample_rate,
          audio_channels: audio_channels,
          audio_bit_rate: "{{ rate }}k",
          block: block
        )
      end
    {% end %}

    # Preset to encode AAC audio files (in an MP4/M4A container).
    class AAC < Preset
      # The number of ffmpeg codec worker threads, if any.
      getter threads : Int32?

      # The target audio bit rate (e.g. `"128k"`).
      getter audio_bit_rate : String

      # The target audio sample rate in Hz.
      getter audio_sample_rate : Int32

      # The target number of audio channels (`nil` preserves the source).
      getter audio_channels : Int32?

      # Creates an AAC preset. The *block* (or captured `&` block) composes
      # additional command arguments before the output mapping.
      def initialize(
        name : String? = nil,
        filename : String? = nil,
        metadata : Metadata? = nil,
        threads : Int32? = FFMPEG.threads,
        audio_bit_rate : String = "128k",
        audio_sample_rate : Int32 = 48_000,
        audio_channels : Int32? = 2,
        block : Proc(CommandArgs, Nil)? = nil,
      )
        @threads = threads
        @audio_bit_rate = audio_bit_rate
        @audio_sample_rate = audio_sample_rate
        @audio_channels = audio_channels

        thread_count = threads
        bit_rate = audio_bit_rate
        sample_rate = audio_sample_rate
        channels = audio_channels

        compose = Proc(CommandArgs, Nil).new do |args|
          args.arg("threads", thread_count) if thread_count
          args.format_name("mp4")
          args.arg("brand", "M4A ")
          args.muxing_flags("+faststart")
          args.arg("map_chapters", "-1")
          args.audio_codec_name("aac")

          block.try(&.call(args))

          args.map(args.media.audio_mapping_id) do
            args.audio_bit_rate(bit_rate)
            args.audio_sample_rate(sample_rate)
            args.audio_channels(channels) if channels
          end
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
        audio_bit_rate : String = "128k",
        audio_sample_rate : Int32 = 48_000,
        audio_channels : Int32? = 2,
        &block : CommandArgs ->
      )
        new(
          name: name,
          filename: filename,
          metadata: metadata,
          threads: threads,
          audio_bit_rate: audio_bit_rate,
          audio_sample_rate: audio_sample_rate,
          audio_channels: audio_channels,
          block: block
        )
      end
    end
  end
end
