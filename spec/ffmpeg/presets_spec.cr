require "../spec_helper"

describe FFMPEG::Presets do
  describe ".aac_128k / .aac_192k / .aac_320k" do
    it "builds AAC presets with the documented defaults" do
      {
        FFMPEG::Presets.aac_128k => {"AAC 128k", "128k"},
        FFMPEG::Presets.aac_192k => {"AAC 192k", "192k"},
        FFMPEG::Presets.aac_320k => {"AAC 320k", "320k"},
      }.each do |preset, (name, bit_rate)|
        preset.name.should eq(name)
        preset.audio_bit_rate.should eq(bit_rate)
        preset.audio_sample_rate.should eq(48_000)
        preset.audio_channels.should eq(2)
        preset.filename(basename: "out").should eq("out.m4a")
      end
    end

    it "composes the AAC command arguments" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

      FFMPEG::Presets.aac_128k.args(media).should eq([
        "-f", "mp4",
        "-brand", "M4A ",
        "-movflags", "+faststart",
        "-map_chapters", "-1",
        "-c:a", "aac",
        "-map", "a:0",
        "-b:a", "128k",
        "-ar", "48000",
        "-ac", "2",
      ])
    end

    it "includes the thread count and a custom block" do
      FFMPEG.threads = 3
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))

      args = FFMPEG::Presets.aac_128k(&.raw_arg("-custom")).args(media)

      args.first(2).should eq(["-threads", "3"])
      args.should contain("-custom")
    ensure
      FFMPEG.threads = nil
    end
  end

  describe ".h264_144p through .h264_4k" do
    it "builds H.264 presets with the documented defaults" do
      {
        FFMPEG::Presets.h264_144p  => {"H.264 144p", "out.144p.mp4", 256, 144, "ultrafast", "baseline", 30, 28},
        FFMPEG::Presets.h264_240p  => {"H.264 240p", "out.240p.mp4", 426, 240, "ultrafast", "baseline", 30, 28},
        FFMPEG::Presets.h264_360p  => {"H.264 360p", "out.360p.mp4", 640, 360, "ultrafast", "baseline", 30, 28},
        FFMPEG::Presets.h264_480p  => {"H.264 480p", "out.480p.mp4", 854, 480, "fast", "main", 30, 27},
        FFMPEG::Presets.h264_720p  => {"H.264 720p", "out.720p.mp4", 1280, 720, "fast", "high", 60, 27},
        FFMPEG::Presets.h264_1080p => {"H.264 1080p", "out.1080p.mp4", 1920, 1080, "fast", "high", 60, 27},
        FFMPEG::Presets.h264_1440p => {"H.264 2K", "out.2k.mp4", 2560, 1440, "fast", "high", 60, 26},
        FFMPEG::Presets.h264_4k    => {"H.264 4K", "out.4k.mp4", 3840, 2160, "fast", "high", 60, 26},
      }.each do |preset, expected|
        name, filename, max_width, max_height, video_preset, video_profile, frame_rate, crf = expected

        preset.name.should eq(name)
        preset.filename(basename: "out").should eq(filename)
        preset.max_width.should eq(max_width)
        preset.max_height.should eq(max_height)
        preset.video_preset.should eq(video_preset)
        preset.video_profile.should eq(video_profile)
        preset.frame_rate.should eq(frame_rate)
        preset.constant_rate_factor.should eq(crf)
        preset.pixel_format.should eq("yuv420p")
      end
    end

    it "composes the H.264 command arguments" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

      FFMPEG::Presets.h264_360p.args(media).should eq([
        "-f", "mp4",
        "-movflags", "+faststart",
        "-map_chapters", "-1",
        "-c:v", "libx264",
        "-c:a", "aac",
        "-map", "v:0",
        "-preset:v", "ultrafast",
        "-profile:v", "baseline",
        "-r", "30",
        "-crf", "28",
        "-filter:v", "format=pix_fmts=yuv420p,scale=w=-2:h=360",
        "-map", "a:0",
        "-b:a", "128k",
        "-ar", "48000",
        "-ac", "2",
      ])
    end

    it "supports a custom block before the mappings" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      args = FFMPEG::Presets.h264_360p(&.raw_arg("-custom")).args(media)
      args.index("-custom").as(Int32).should be < args.index("-map").as(Int32)
    end
  end

  describe FFMPEG::Presets::H264 do
    describe "#fits?" do
      it "answers based on the media dimensions" do
        media_4k = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
        media_small = FFMPEG::Media.new(fixture_media_file("landscape@smol.webm"))
        audio = FFMPEG::Media.new(fixture_media_file("hello.wav"))

        FFMPEG::Presets.h264_1080p.fits?(media_4k).should be_true
        FFMPEG::Presets.h264_4k.fits?(media_4k).should be_true
        FFMPEG::Presets.h264_1080p.fits?(media_small).should be_false
        FFMPEG::Presets.h264_1080p.fits?(audio).should be_false
      end

      it "handles presets bound on a single dimension" do
        media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

        FFMPEG::Presets::H264.new(max_width: 1920).fits?(media).should be_true
        FFMPEG::Presets::H264.new(max_height: 1080).fits?(media).should be_true
        FFMPEG::Presets::H264.new.fits?(media).should be_true
      end
    end

    describe "#format_filter / #scale_filter / #dar_filter" do
      it "builds the video filters" do
        media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
        preset = FFMPEG::Presets.h264_360p

        preset.format_filter.to_s.should eq("format=pix_fmts=yuv420p")
        preset.scale_filter(media).as(FFMPEG::Filters::Scale).to_s.should eq("scale=w=-2:h=360")
        preset.dar_filter(media).as(FFMPEG::Filters::SetDAR).to_s.should eq("setdar=16/9")
      end

      it "returns nil filters when they do not apply" do
        audio = FFMPEG::Media.new(fixture_media_file("hello.wav"))
        preset = FFMPEG::Presets::H264.new

        preset.scale_filter(audio).should be_nil
        preset.dar_filter(audio).should be_nil
      end
    end
  end

  describe FFMPEG::Presets::DASH do
    it "composes the DASH base arguments" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      preset = FFMPEG::Presets::DASH.new(segment_duration: 2) do |args|
        args.raw_arg("-custom")
      end

      preset.args(media).should eq([
        "-f", "dash",
        "-use_template", "1",
        "-use_timeline", "1",
        "-seg_duration", "2",
        "-avoid_negative_ts", "make_zero",
        "-movflags", "frag_keyframe+empty_moov+default_base_moof",
        "-map_chapters", "-1",
        "-custom",
      ])
    end

    describe ".aac_128k / .aac_192k / .aac_320k" do
      it "builds DASH AAC presets" do
        preset = FFMPEG::Presets::DASH.aac_192k
        preset.name.should eq("DASH AAC 192k")
        preset.audio_bit_rate.should eq("192k")
        preset.segment_duration.should eq(4)
        preset.filename(basename: "out").should eq("out.mpd")
      end

      it "composes audio-only adaptation sets" do
        media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
        args = FFMPEG::Presets::DASH.aac_128k.args(media)

        args.should contain("-adaptation_sets")
        args[args.index("-adaptation_sets").as(Int32) + 1].should eq("id=0,streams=a")
        args.should contain("-c:a")
        # The sample rate and channel count are clamped to the mono 44.1kHz source.
        args.last(8).should eq(["-map", "a:0", "-b:a", "128k", "-ar", "44100", "-ac", "1"])
      end

      it "skips the adaptation sets without audio streams" do
        media = FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4"))
        FFMPEG::Presets::DASH.aac_128k.args(media).should_not contain("-adaptation_sets")
      end
    end

    describe ".h264_360p through .h264_4k" do
      it "builds DASH H.264 presets with ladders" do
        {
          FFMPEG::Presets::DASH.h264_360p  => {"DASH H.264 360p", 1},
          FFMPEG::Presets::DASH.h264_480p  => {"DASH H.264 480p", 2},
          FFMPEG::Presets::DASH.h264_720p  => {"DASH H.264 720p", 3},
          FFMPEG::Presets::DASH.h264_1080p => {"DASH H.264 1080p", 4},
          FFMPEG::Presets::DASH.h264_1440p => {"DASH H.264 1440p", 5},
          FFMPEG::Presets::DASH.h264_4k    => {"DASH H.264 4K", 6},
        }.each do |preset, (name, ladder_size)|
          preset.name.should eq(name)
          preset.h264_presets.size.should eq(ladder_size)
          preset.ld_h264_presets.size.should eq(2)
          preset.keyframe_interval.should eq(2)
          preset.filename(basename: "out").should eq("out.mpd")
        end
      end

      describe "#usable_h264_presets" do
        it "selects the presets that fit the media" do
          media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
          usable = FFMPEG::Presets::DASH.h264_1080p.usable_h264_presets(media)
          usable.size.should eq(4)
        end

        it "falls back to the low-definition presets for small media" do
          media = media_with_metadata(ffprobe_json(
            "mov,mp4,m4a,3gp,3g2,mj2",
            streams: %([{"index": 0, "codec_type": "video", "codec_name": "h264", "width": 320, "height": 180}])
          ))
          usable = FFMPEG::Presets::DASH.h264_1080p.usable_h264_presets(media)
          usable.each(&.fits?(media).should(be_true))
          usable.size.should eq(1)
          usable.first.max_height.should eq(144)
        end

        it "falls back to the smallest preset when nothing fits" do
          media = FFMPEG::Media.new(fixture_media_file("landscape@smol.webm"))
          usable = FFMPEG::Presets::DASH.h264_360p.usable_h264_presets(media)
          usable.size.should eq(1)
          usable.first.max_height.should eq(144)
          usable.first.fits?(media).should be_false
        end
      end

      it "composes one video representation per usable preset" do
        media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
        args = FFMPEG::Presets::DASH.h264_480p.args(media)

        args.should contain("-adaptation_sets")
        args[args.index("-adaptation_sets").as(Int32) + 1].should eq("id=0,streams=v id=1,streams=a")
        args.count("-map").should eq(3) # two video representations + one audio
        args.should contain("-filter:v:0")
        args.should contain("-filter:v:1")
        args.should contain("-keyint_min:0")
        args.should contain("-g:1")
        args.should contain("-force_key_frames:0")
        args.should contain("-sc_threshold")
      end

      it "composes a video-only adaptation set for silent media" do
        media = FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4"))
        args = FFMPEG::Presets::DASH.h264_360p.args(media)

        args[args.index("-adaptation_sets").as(Int32) + 1].should eq("id=0,streams=v")
        args.should contain("-filter:v:0")
      end

      it "composes an audio-only adaptation set for audio media" do
        media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
        args = FFMPEG::Presets::DASH.h264_360p.args(media)

        args[args.index("-adaptation_sets").as(Int32) + 1].should eq("id=0,streams=a")
        args.count("-map").should eq(1)
      end
    end
  end
end
