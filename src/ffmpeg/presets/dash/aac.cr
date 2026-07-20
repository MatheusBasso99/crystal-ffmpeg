require "../dash"

module FFMPEG
  module Presets
    class DASH < Preset
      {% for rate in [128, 192, 320] %}
        # Returns a `DASH::AAC` preset producing {{ rate }}k DASH AAC audio.
        def self.aac_{{ rate }}k(
          name : String? = "DASH AAC {{ rate }}k",
          filename : String? = "%<basename>s.mpd",
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          segment_duration : Int32 = 4,
          audio_sample_rate : Int32 = 48_000,
          audio_channels : Int32? = 2,
        ) : AAC
          AAC.new(
            name: name,
            filename: filename,
            metadata: metadata,
            threads: threads,
            segment_duration: segment_duration,
            audio_sample_rate: audio_sample_rate,
            audio_channels: audio_channels,
            audio_bit_rate: "{{ rate }}k"
          )
        end

        # :ditto:
        def self.aac_{{ rate }}k(
          name : String? = "DASH AAC {{ rate }}k",
          filename : String? = "%<basename>s.mpd",
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          segment_duration : Int32 = 4,
          audio_sample_rate : Int32 = 48_000,
          audio_channels : Int32? = 2,
          &block : CommandArgs ->
        ) : AAC
          AAC.new(
            name: name,
            filename: filename,
            metadata: metadata,
            threads: threads,
            segment_duration: segment_duration,
            audio_sample_rate: audio_sample_rate,
            audio_channels: audio_channels,
            audio_bit_rate: "{{ rate }}k",
            block: block
          )
        end
      {% end %}

      # Preset to encode DASH AAC audio files.
      class AAC < DASH
        # The target audio bit rate (e.g. `"128k"`).
        getter audio_bit_rate : String

        # The target audio sample rate in Hz.
        getter audio_sample_rate : Int32

        # The target number of audio channels (`nil` preserves the source).
        getter audio_channels : Int32?

        # Creates a DASH AAC preset. The *block* (or captured `&` block)
        # composes additional command arguments before the output mapping.
        def initialize(
          name : String? = nil,
          filename : String? = nil,
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          segment_duration : Int32 = 4,
          audio_bit_rate : String = "128k",
          audio_sample_rate : Int32 = 48_000,
          audio_channels : Int32? = 2,
          block : Proc(CommandArgs, Nil)? = nil,
        )
          @audio_bit_rate = audio_bit_rate
          @audio_sample_rate = audio_sample_rate
          @audio_channels = audio_channels

          target_bit_rate = audio_bit_rate
          target_sample_rate = audio_sample_rate
          target_channels = audio_channels

          compose = Proc(CommandArgs, Nil).new do |args|
            args.arg("adaptation_sets", "id=0,streams=a") if args.media.audio_streams?

            args.audio_codec_name("aac")

            block.try(&.call(args))

            args.map(args.media.audio_mapping_id) do
              args.audio_bit_rate(target_bit_rate)
              args.audio_sample_rate(target_sample_rate)
              args.audio_channels(target_channels) if target_channels
            end
            nil
          end

          super(
            name: name,
            filename: filename,
            metadata: metadata,
            threads: threads,
            segment_duration: segment_duration,
            block: compose
          )
        end

        # :ditto:
        def self.new(
          name : String? = nil,
          filename : String? = nil,
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          segment_duration : Int32 = 4,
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
            segment_duration: segment_duration,
            audio_bit_rate: audio_bit_rate,
            audio_sample_rate: audio_sample_rate,
            audio_channels: audio_channels,
            block: block
          )
        end
      end
    end
  end
end
