require "../../filter"
require "../../filters/fps"
require "../../filters/split"
require "../dash"
require "../h264"

module FFMPEG
  module Presets
    class DASH < Preset
      {% begin %}
        {% variants = [
             {method: "h264_360p", name: "DASH H.264 360p", simple: true, uhd: false,
              hd: [{factory: "h264_360p", rate: "frame_rate"}]},
             {method: "h264_480p", name: "DASH H.264 480p", simple: true, uhd: false,
              hd: [{factory: "h264_480p", rate: "frame_rate"},
                   {factory: "h264_360p", rate: "frame_rate"}]},
             {method: "h264_720p", name: "DASH H.264 720p", simple: false, uhd: false,
              hd: [{factory: "h264_720p", rate: "hd_frame_rate"},
                   {factory: "h264_480p", rate: "sd_frame_rate"},
                   {factory: "h264_360p", rate: "sd_frame_rate"}]},
             {method: "h264_1080p", name: "DASH H.264 1080p", simple: false, uhd: false,
              hd: [{factory: "h264_1080p", rate: "hd_frame_rate"},
                   {factory: "h264_720p", rate: "hd_frame_rate"},
                   {factory: "h264_480p", rate: "sd_frame_rate"},
                   {factory: "h264_360p", rate: "sd_frame_rate"}]},
             {method: "h264_1440p", name: "DASH H.264 1440p", simple: false, uhd: false,
              hd: [{factory: "h264_1440p", rate: "hd_frame_rate"},
                   {factory: "h264_1080p", rate: "hd_frame_rate"},
                   {factory: "h264_720p", rate: "hd_frame_rate"},
                   {factory: "h264_480p", rate: "sd_frame_rate"},
                   {factory: "h264_360p", rate: "sd_frame_rate"}]},
             {method: "h264_4k", name: "DASH H.264 4K", simple: false, uhd: true,
              hd: [{factory: "h264_4k", rate: "uhd_frame_rate"},
                   {factory: "h264_1440p", rate: "hd_frame_rate"},
                   {factory: "h264_1080p", rate: "hd_frame_rate"},
                   {factory: "h264_720p", rate: "hd_frame_rate"},
                   {factory: "h264_480p", rate: "sd_frame_rate"},
                   {factory: "h264_360p", rate: "sd_frame_rate"}]},
           ] %}
        {% for variant in variants %}
          {% for blocked in [false, true] %}
            # Returns a `DASH::H264` preset producing a {{ variant[:name].id }}
            # adaptive ladder.
            def self.{{ variant[:method].id }}(
              name : String? = {{ variant[:name] }},
              filename : String? = "%<basename>s.mpd",
              metadata : Metadata? = nil,
              threads : Int32? = FFMPEG.threads,
              segment_duration : Int32 = 4,
              keyframe_interval : Int32 = 2,
              audio_bit_rate : String = "128k",
              audio_sample_rate : Int32 = 48_000,
              {% if variant[:simple] %}
                frame_rate : Int32 = 30,
                ld_frame_rate : Int32 = 24,
              {% else %}
                ld_frame_rate : Int32 = 24,
                sd_frame_rate : Int32 = 30,
                {% if variant[:uhd] %}
                  hd_frame_rate : Int32 = 60,
                  uhd_frame_rate : Int32 = 60,
                {% else %}
                  hd_frame_rate : Int32 = 30,
                {% end %}
              {% end %}
              {% if blocked %}
                &block : CommandArgs ->
              {% end %}
            ) : H264
              H264.new(
                name: name,
                filename: filename,
                metadata: metadata,
                threads: threads,
                segment_duration: segment_duration,
                keyframe_interval: keyframe_interval,
                h264_presets: [
                  {% for entry in variant[:hd] %}
                    Presets.{{ entry[:factory].id }}(
                      audio_bit_rate: audio_bit_rate,
                      audio_sample_rate: audio_sample_rate,
                      frame_rate: {{ entry[:rate].id }}
                    ),
                  {% end %}
                ] of Presets::H264,
                ld_h264_presets: [
                  Presets.h264_240p(
                    audio_bit_rate: audio_bit_rate,
                    audio_sample_rate: audio_sample_rate,
                    frame_rate: ld_frame_rate
                  ),
                  Presets.h264_144p(
                    audio_bit_rate: audio_bit_rate,
                    audio_sample_rate: audio_sample_rate,
                    frame_rate: ld_frame_rate
                  ),
                ] of Presets::H264,
                {% if blocked %}
                  block: block
                {% end %}
              )
            end
          {% end %}
        {% end %}
      {% end %}

      # Preset to encode DASH H.264 video files: every usable H.264 preset
      # becomes one representation of the default video stream, encoded in a
      # single ffmpeg command.
      class H264 < DASH
        # The interval between keyframes in seconds.
        getter keyframe_interval : Int32

        # The H.264 presets used for the video representations
        # and the audio stream.
        getter h264_presets : Array(Presets::H264)

        # The H.264 presets used when the media is too small
        # for every regular preset.
        getter ld_h264_presets : Array(Presets::H264)

        # Creates a DASH H.264 preset. The *block* (or captured `&` block)
        # composes additional command arguments before the output mappings.
        def initialize(
          name : String? = nil,
          filename : String? = nil,
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          segment_duration : Int32 = 4,
          keyframe_interval : Int32 = 2,
          h264_presets : Array(Presets::H264) = [
            Presets.h264_1080p, Presets.h264_720p, Presets.h264_480p, Presets.h264_360p,
          ] of Presets::H264,
          ld_h264_presets : Array(Presets::H264) = [
            Presets.h264_240p, Presets.h264_144p,
          ] of Presets::H264,
          block : Proc(CommandArgs, Nil)? = nil,
        )
          @keyframe_interval = keyframe_interval
          @h264_presets = h264_presets
          @ld_h264_presets = ld_h264_presets

          interval = keyframe_interval
          primary = h264_presets
          low_definition = ld_h264_presets

          compose = Proc(CommandArgs, Nil).new do |args|
            media = args.media
            args.scene_change_threshold(0)

            adaptation_sets = H264.adaptation_sets_for(media)
            args.arg("adaptation_sets", adaptation_sets) if adaptation_sets

            args.video_codec_name("libx264")
            args.audio_codec_name("aac")

            block.try(&.call(args))

            usable = H264.usable(primary, low_definition, media)
            first = usable.first

            if media.video_streams?
              args.video_preset(first.video_preset)
              args.video_profile(first.video_profile)
              args.constant_rate_factor(first.constant_rate_factor, stream_type: "v")

              usable.each_with_index do |h264_preset, index|
                H264.compose_representation(args, media, h264_preset, interval, index)
              end
            end

            args.map(media.audio_mapping_id) do
              args.audio_bit_rate(first.audio_bit_rate)
              args.audio_sample_rate(first.audio_sample_rate)
              if channels = first.audio_channels
                args.audio_channels(channels)
              end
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
          keyframe_interval : Int32 = 2,
          h264_presets : Array(Presets::H264) = [
            Presets.h264_1080p, Presets.h264_720p, Presets.h264_480p, Presets.h264_360p,
          ] of Presets::H264,
          ld_h264_presets : Array(Presets::H264) = [
            Presets.h264_240p, Presets.h264_144p,
          ] of Presets::H264,
          &block : CommandArgs ->
        )
          new(
            name: name,
            filename: filename,
            metadata: metadata,
            threads: threads,
            segment_duration: segment_duration,
            keyframe_interval: keyframe_interval,
            h264_presets: h264_presets,
            ld_h264_presets: ld_h264_presets,
            block: block
          )
        end

        # Returns the presets that fit the media: the regular presets when
        # any fit, otherwise the low-definition presets, otherwise the last
        # low-definition (or regular) preset as a fallback.
        def usable_h264_presets(media : Media) : Array(Presets::H264)
          H264.usable(@h264_presets, @ld_h264_presets, media)
        end

        # Composes one video representation of the default video stream:
        # frame rate, filters and keyframe cadence for the given preset.
        protected def self.compose_representation(
          args : CommandArgs,
          media : Media,
          h264_preset : Presets::H264,
          keyframe_interval : Int32,
          index : Int32,
        ) : Nil
          args.map(media.video_mapping_id) do
            rate = args.adjusted_frame_rate(h264_preset.frame_rate)
            args.filters(
              Filters.fps(rate),
              h264_preset.format_filter,
              h264_preset.scale_filter(media),
              h264_preset.dar_filter(media),
              stream_index: index
            )
            args.min_keyframe_interval(keyframe_interval * rate, stream_index: index)
            args.max_keyframe_interval(keyframe_interval * rate, stream_index: index)
            args.force_keyframes("expr:gte(t,n_forced*#{keyframe_interval})", stream_index: index)
          end
        end

        # The `-adaptation_sets` value for the media's stream layout,
        # or `nil` when the media has neither video nor audio streams.
        protected def self.adaptation_sets_for(media : Media) : String?
          if media.video_streams? && media.audio_streams?
            "id=0,streams=v id=1,streams=a"
          elsif media.video_streams?
            "id=0,streams=v"
          elsif media.audio_streams?
            "id=0,streams=a"
          end
        end

        protected def self.usable(
          h264_presets : Array(Presets::H264),
          ld_h264_presets : Array(Presets::H264),
          media : Media,
        ) : Array(Presets::H264)
          result = h264_presets.select(&.fits?(media))
          return result unless result.empty?

          result = ld_h264_presets.select(&.fits?(media))
          return result unless result.empty?

          fallback = ld_h264_presets.last? || h264_presets.last?
          fallback ? [fallback] : [] of Presets::H264
        end
      end
    end
  end
end
