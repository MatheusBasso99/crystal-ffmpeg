require "../filters/format"
require "../filters/scale"
require "../filters/set_dar"
require "../preset"

module FFMPEG
  module Presets
    {% begin %}
      {% variants = [
           {method: "h264_144p", name: "H.264 144p", file: "%<basename>s.144p.mp4",
            preset: "ultrafast", profile: "baseline", rate: 30, crf: 28, width: 256, height: 144},
           {method: "h264_240p", name: "H.264 240p", file: "%<basename>s.240p.mp4",
            preset: "ultrafast", profile: "baseline", rate: 30, crf: 28, width: 426, height: 240},
           {method: "h264_360p", name: "H.264 360p", file: "%<basename>s.360p.mp4",
            preset: "ultrafast", profile: "baseline", rate: 30, crf: 28, width: 640, height: 360},
           {method: "h264_480p", name: "H.264 480p", file: "%<basename>s.480p.mp4",
            preset: "fast", profile: "main", rate: 30, crf: 27, width: 854, height: 480},
           {method: "h264_720p", name: "H.264 720p", file: "%<basename>s.720p.mp4",
            preset: "fast", profile: "high", rate: 60, crf: 27, width: 1280, height: 720},
           {method: "h264_1080p", name: "H.264 1080p", file: "%<basename>s.1080p.mp4",
            preset: "fast", profile: "high", rate: 60, crf: 27, width: 1920, height: 1080},
           {method: "h264_1440p", name: "H.264 2K", file: "%<basename>s.2k.mp4",
            preset: "fast", profile: "high", rate: 60, crf: 26, width: 2560, height: 1440},
           {method: "h264_4k", name: "H.264 4K", file: "%<basename>s.4k.mp4",
            preset: "fast", profile: "high", rate: 60, crf: 26, width: 3840, height: 2160},
         ] %}
      {% for variant in variants %}
        # Returns a `H264` preset producing {{ variant[:name].id }} video
        # (max {{ variant[:width] }}x{{ variant[:height] }}) with AAC audio.
        def self.{{ variant[:method].id }}(
          name : String? = {{ variant[:name] }},
          filename : String? = {{ variant[:file] }},
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          audio_bit_rate : String = "128k",
          audio_sample_rate : Int32 = 48_000,
          audio_channels : Int32? = 2,
          video_preset : String = {{ variant[:preset] }},
          video_profile : String = {{ variant[:profile] }},
          frame_rate : Int32 = {{ variant[:rate] }},
          constant_rate_factor : Int32 = {{ variant[:crf] }},
          pixel_format : String = "yuv420p",
        ) : H264
          H264.new(
            name: name,
            filename: filename,
            metadata: metadata,
            threads: threads,
            audio_bit_rate: audio_bit_rate,
            audio_sample_rate: audio_sample_rate,
            audio_channels: audio_channels,
            video_preset: video_preset,
            video_profile: video_profile,
            frame_rate: frame_rate,
            constant_rate_factor: constant_rate_factor,
            pixel_format: pixel_format,
            max_width: {{ variant[:width] }},
            max_height: {{ variant[:height] }}
          )
        end

        # :ditto:
        def self.{{ variant[:method].id }}(
          name : String? = {{ variant[:name] }},
          filename : String? = {{ variant[:file] }},
          metadata : Metadata? = nil,
          threads : Int32? = FFMPEG.threads,
          audio_bit_rate : String = "128k",
          audio_sample_rate : Int32 = 48_000,
          audio_channels : Int32? = 2,
          video_preset : String = {{ variant[:preset] }},
          video_profile : String = {{ variant[:profile] }},
          frame_rate : Int32 = {{ variant[:rate] }},
          constant_rate_factor : Int32 = {{ variant[:crf] }},
          pixel_format : String = "yuv420p",
          &block : CommandArgs ->
        ) : H264
          H264.new(
            name: name,
            filename: filename,
            metadata: metadata,
            threads: threads,
            audio_bit_rate: audio_bit_rate,
            audio_sample_rate: audio_sample_rate,
            audio_channels: audio_channels,
            video_preset: video_preset,
            video_profile: video_profile,
            frame_rate: frame_rate,
            constant_rate_factor: constant_rate_factor,
            pixel_format: pixel_format,
            max_width: {{ variant[:width] }},
            max_height: {{ variant[:height] }},
            block: block
          )
        end
      {% end %}
    {% end %}

    # Preset to encode H.264 video files with AAC audio.
    class H264 < Preset
      # The number of ffmpeg codec worker threads, if any.
      getter threads : Int32?

      # The target audio bit rate (e.g. `"128k"`).
      getter audio_bit_rate : String

      # The target audio sample rate in Hz.
      getter audio_sample_rate : Int32

      # The target number of audio channels (`nil` preserves the source).
      getter audio_channels : Int32?

      # The x264 encoder preset (e.g. `"fast"`).
      getter video_preset : String

      # The H.264 profile (e.g. `"high"`).
      getter video_profile : String

      # The target frame rate.
      getter frame_rate : Int32

      # The constant rate factor.
      getter constant_rate_factor : Int32

      # The target pixel format.
      getter pixel_format : String

      # The maximum output width, if any.
      getter max_width : Int32?

      # The maximum output height, if any.
      getter max_height : Int32?

      # Creates a H.264 preset. The *block* (or captured `&` block) composes
      # additional command arguments before the output mappings.
      def initialize(
        name : String? = nil,
        filename : String? = nil,
        metadata : Metadata? = nil,
        threads : Int32? = FFMPEG.threads,
        audio_bit_rate : String = "128k",
        audio_sample_rate : Int32 = 48_000,
        audio_channels : Int32? = 2,
        video_preset : String = "fast",
        video_profile : String = "high",
        frame_rate : Int32 = 30,
        constant_rate_factor : Int32 = 23,
        pixel_format : String = "yuv420p",
        max_width : Int32? = nil,
        max_height : Int32? = nil,
        block : Proc(CommandArgs, Nil)? = nil,
      )
        @threads = threads
        @audio_bit_rate = audio_bit_rate
        @audio_sample_rate = audio_sample_rate
        @audio_channels = audio_channels
        @video_preset = video_preset
        @video_profile = video_profile
        @frame_rate = frame_rate
        @constant_rate_factor = constant_rate_factor
        @pixel_format = pixel_format
        @max_width = max_width
        @max_height = max_height

        thread_count = threads
        target_audio_bit_rate = audio_bit_rate
        target_audio_sample_rate = audio_sample_rate
        target_audio_channels = audio_channels
        target_video_preset = video_preset
        target_video_profile = video_profile
        target_frame_rate = frame_rate
        target_crf = constant_rate_factor
        target_pixel_format = pixel_format
        target_max_width = max_width
        target_max_height = max_height

        compose = Proc(CommandArgs, Nil).new do |args|
          args.arg("threads", thread_count) if thread_count
          args.format_name("mp4")
          args.muxing_flags("+faststart")
          args.arg("map_chapters", "-1")
          args.video_codec_name("libx264")
          args.audio_codec_name("aac")

          block.try(&.call(args))

          args.map(args.media.video_mapping_id) do
            args.video_preset(target_video_preset)
            args.video_profile(target_video_profile)
            args.frame_rate(target_frame_rate)
            args.constant_rate_factor(target_crf)
            args.filters(
              Filters.format(pixel_formats: target_pixel_format),
              H264.scale_for(args.media, target_max_width, target_max_height)
            )
          end

          args.map(args.media.audio_mapping_id) do
            args.audio_bit_rate(target_audio_bit_rate)
            args.audio_sample_rate(target_audio_sample_rate)
            args.audio_channels(target_audio_channels) if target_audio_channels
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
        video_preset : String = "fast",
        video_profile : String = "high",
        frame_rate : Int32 = 30,
        constant_rate_factor : Int32 = 23,
        pixel_format : String = "yuv420p",
        max_width : Int32? = nil,
        max_height : Int32? = nil,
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
          video_preset: video_preset,
          video_profile: video_profile,
          frame_rate: frame_rate,
          constant_rate_factor: constant_rate_factor,
          pixel_format: pixel_format,
          max_width: max_width,
          max_height: max_height,
          block: block
        )
      end

      # Whether the media is large enough for this preset's target
      # resolution (never returns `true` for media without dimensions).
      def fits?(media : Media) : Bool
        raw_width = media.raw_width
        raw_height = media.raw_height
        return false unless raw_width && raw_height

        max_width = @max_width
        max_height = @max_height
        if max_width && max_height
          raw_width >= max_width || raw_height >= max_height
        elsif max_width
          raw_width >= max_width
        elsif max_height
          raw_height >= max_height
        else
          true
        end
      end

      # The pixel-format `format` filter for this preset.
      def format_filter : Filters::Format
        Filters.format(pixel_formats: @pixel_format)
      end

      # The `scale` filter fitting the media within this preset's bounds,
      # or `nil` when the preset has no bounds.
      def scale_filter(media : Media) : Filters::Scale?
        H264.scale_for(media, @max_width, @max_height)
      end

      # The `setdar` filter preserving the media's display aspect ratio,
      # or `nil` when the media has none.
      def dar_filter(media : Media) : Filters::SetDAR?
        media.display_aspect_ratio.try { |ratio| Filters.set_dar(ratio) }
      end

      protected def self.scale_for(media : Media, max_width : Int32?, max_height : Int32?) : Filters::Scale?
        return unless max_width || max_height

        Filters::Scale.contained(media, max_width: max_width, max_height: max_height)
      end
    end
  end
end
