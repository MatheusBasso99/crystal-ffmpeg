require "../spec_helper"

describe FFMPEG::Media do
  describe "#initialize" do
    context "when load is set to false" do
      it "does not load the media" do
        media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"), load: false)
        media.loaded?.should be_false
        media.path.should eq(fixture_media_file("landscape@4k60.mp4"))
      end

      it "autoloads the media on demand" do
        media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"), load: false)
        media.valid?.should be_true
        media.loaded?.should be_true
        media.video_streams?.should be_true
      end

      context "and autoload is set to false" do
        it "does not autoload the media on demand" do
          media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"), load: false, autoload: false)

          expect_raises(FFMPEG::Error, /media not loaded/i) do
            media.valid?
          end
          media.loaded?.should be_false
        end
      end
    end

    it "accepts Path input and extra ffprobe arguments" do
      media = FFMPEG::Media.new(Path.new(fixture_media_file("hello.wav")), "-v", "quiet", load: true)
      media.audio?.should be_true
    end
  end

  describe "#load!" do
    it "loads the media once" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)
      media.load!.should be_true

      # Break the ffprobe binary: a second load! must be a cached no-op.
      with_fake_ffprobe(stdout: "", exit_code: 1) do
        media.load!.should be_true
      end
    end

    context "when the file does not exist" do
      it "raises an error" do
        expect_raises(FFMPEG::Media::LoadError, /no such file or directory/i) do
          FFMPEG::Media.new(fixture_media_file("missing.mp4"))
        end
      end
    end

    context "when the remote file does not exist" do
      it "raises an error" do
        expect_raises(FFMPEG::Media::LoadError, /404 not found/i) do
          FFMPEG::Media.new(remote_media_url("missing.mp4"))
        end
      end
    end

    context "when the remote file was moved" do
      it "follows the redirect" do
        media = FFMPEG::Media.new(remote_media_url("moved", "hello.wav"))
        media.valid?.should be_true
      end
    end

    context "when the ffprobe output contains an error" do
      it "raises an error" do
        expect_raises(FFMPEG::Media::LoadError, /invalid data found/i) do
          FFMPEG::Media.new(fixture_media_file("broken.mp4"))
        end
      end

      it "exposes the raw output on the error" do
        error = expect_raises(FFMPEG::Media::LoadError) do
          FFMPEG::Media.new(fixture_media_file("broken.mp4"))
        end
        error.output.should contain("error")
      end
    end

    context "when the ffprobe output contains bad JSON" do
      it "raises an error" do
        with_fake_ffprobe_files(stdout_file: fixture_file("outputs", "ffprobe-bad-json.txt")) do
          expect_raises(FFMPEG::Media::LoadError, /unexpected/i) do
            FFMPEG::Media.new("whatever.mp4")
          end
        end
      end
    end

    context "when the ffprobe output contains ISO-8859-1 byte sequences" do
      it "does not raise an error" do
        with_fake_ffprobe_files(stdout_file: fixture_file("outputs", "ffprobe-iso8859.txt")) do
          FFMPEG::Media.new("whatever.mp4").load!.should be_true
        end
      end
    end

    context "when ffprobe hangs (e.g. on a corrupted input)" do
      it "raises a TimeoutError instead of blocking the worker forever" do
        FFMPEG.ffprobe_binary = MOCK_FFMPEG

        with_io_timeout(0.5) do
          started = Time.instant

          expect_raises(FFMPEG::TimeoutError) do
            FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
          end

          (Time.instant - started).should be < 10.seconds
        end
      ensure
        FFMPEG.ffprobe_binary = nil
      end
    end
  end

  describe "#remote? / #local?" do
    it "detects remote http(s) URLs" do
      media = FFMPEG::Media.new("http://example.com/media.mp4", load: false)
      media.remote?.should be_true
      media.local?.should be_false

      media = FFMPEG::Media.new("https://example.com/media.mp4", load: false)
      media.remote?.should be_true
    end

    it "detects local paths" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)
      media.remote?.should be_false
      media.local?.should be_true
    end

    it "treats unparsable paths as local" do
      media = FFMPEG::Media.new("not a uri %%", load: false)
      media.local?.should be_true
    end
  end

  describe "#valid?" do
    context "when the media contains supported and unsupported streams" do
      it "returns true" do
        with_fake_ffprobe_files(
          stdout_file: fixture_file("outputs", "ffprobe-unsupported-audio-stdout.txt"),
          stderr_file: fixture_file("outputs", "ffprobe-unsupported-audio-stderr.txt"),
        ) do
          FFMPEG::Media.new("whatever.mov").valid?.should be_true
        end
      end
    end

    context "when the media contains only unsupported streams" do
      it "returns false" do
        with_fake_ffprobe_files(
          stdout_file: fixture_file("outputs", "ffprobe-unsupported-audio-and-video-stdout.txt"),
          stderr_file: fixture_file("outputs", "ffprobe-unsupported-audio-and-video-stderr.txt"),
        ) do
          FFMPEG::Media.new("whatever.mov").valid?.should be_false
        end
      end
    end

    context "when the media contains only supported streams" do
      it "returns true" do
        FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).valid?.should be_true
      end
    end
  end

  describe "metadata accessors" do
    it "exposes the format metadata" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

      media.size.should eq(File.size(fixture_media_file("landscape@4k60.mp4")))
      media.metadata["format"]["format_name"].should eq(media.format_name)
      media.format_name.should contain("mp4")
      media.format_long_name.should eq("QuickTime / MOV")
      media.duration.should be > 3.0
      media.bit_rate.should be > 0
      media.start_time.should eq(0.0)
      media.streams.size.should eq(2)
      media.tags.should_not be_nil
      media.major_brand.should eq("isom")
      media.codec_names.should eq(Set{"h264", "aac"})
    end
  end

  describe "#include_codec_name?" do
    it "matches any of the given codec names" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      media.include_codec_name?("h264").should be_true
      media.include_codec_name?("vp9", "aac").should be_true
      media.include_codec_name?("vp9", "opus").should be_false
    end
  end

  describe "#video_streams" do
    it "returns the video streams" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      media.video_streams.size.should be >= 1
      media.video_streams.all?(&.video?).should be_true
    end

    it "returns an empty array without video streams" do
      FFMPEG::Media.new(fixture_media_file("hello.wav")).video_streams.should be_empty
    end
  end

  describe "#video_streams?" do
    it "answers based on the video streams" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).video_streams?.should be_true
      FFMPEG::Media.new(fixture_media_file("hello.wav")).video_streams?.should be_false
    end
  end

  describe "#video?" do
    it "returns true with a moving video stream" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).video?.should be_true
    end

    it "returns true with moving and still video streams" do
      FFMPEG::Media.new(fixture_media_file("attached-pic.mov")).video?.should be_true
    end

    it "returns false with only still video streams" do
      FFMPEG::Media.new(fixture_media_file("napoleon.mp3")).video?.should be_false
    end

    it "returns false without video streams" do
      FFMPEG::Media.new(fixture_media_file("hello.wav")).video?.should be_false
    end
  end

  describe "#default_video_stream" do
    it "returns the default video stream" do
      stream = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).default_video_stream
      stream.should be_a(FFMPEG::Stream)
      stream.as(FFMPEG::Stream).video?.should be_true
      stream.as(FFMPEG::Stream).default?.should be_true
    end

    it "returns nil without video streams" do
      FFMPEG::Media.new(fixture_media_file("hello.wav")).default_video_stream.should be_nil
    end
  end

  describe "#hdr?" do
    it "returns false for SDR media" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).hdr?.should be_false
    end

    it "returns false without video streams" do
      FFMPEG::Media.new(fixture_media_file("hello.wav")).hdr?.should be_false
    end

    it "returns true for BT.2020 PQ/HLG media" do
      media = media_with_metadata(ffprobe_json(
        "mov,mp4,m4a,3gp,3g2,mj2",
        streams: <<-JSON
          [{"index": 0, "codec_type": "video", "codec_name": "hevc",
            "color_primaries": "bt2020", "color_space": "bt2020nc", "color_transfer": "smpte2084"}]
          JSON
      ))
      media.hdr?.should be_true
    end
  end

  describe "#rotated?" do
    it "answers based on the default video stream" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).rotated?.should be_false
      FFMPEG::Media.new(fixture_media_file("rotated@90.mov")).rotated?.should be_true
      FFMPEG::Media.new(fixture_media_file("rotated@180.mov")).rotated?.should be_false
      FFMPEG::Media.new(fixture_media_file("hello.wav")).rotated?.should be_false
    end
  end

  describe "#portrait? / #landscape?" do
    it "answers based on the default video stream" do
      landscape = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      landscape.portrait?.should be_false
      landscape.landscape?.should be_true

      portrait = FFMPEG::Media.new(fixture_media_file("portrait@4k60.mp4"))
      portrait.portrait?.should be_true
      portrait.landscape?.should be_false

      audio = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      audio.portrait?.should be_false
      audio.landscape?.should be_false
    end
  end

  describe "#width / #height" do
    it "returns the rotation-corrected dimensions" do
      landscape = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      landscape.width.should eq(3840)
      landscape.height.should eq(2160)

      portrait = FFMPEG::Media.new(fixture_media_file("portrait@4k60.mp4"))
      portrait.width.should eq(2160)
      portrait.height.should eq(3840)
      portrait.raw_width.should eq(3840)
      portrait.raw_height.should eq(2160)
    end
  end

  describe "#rotation" do
    it "returns nil when not rotated" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).rotation.should be_nil
    end

    {90, 180, 270}.each do |rotation|
      it "returns #{rotation} for media rotated at #{rotation}" do
        FFMPEG::Media.new(fixture_media_file("rotated@#{rotation}.mov")).rotation.should eq(rotation)
      end
    end
  end

  describe "#resolution" do
    it "returns the rotation-corrected resolution" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).resolution.should eq("3840x2160")
      FFMPEG::Media.new(fixture_media_file("portrait@4k60.mp4")).resolution.should eq("2160x3840")
    end
  end

  describe "#display_aspect_ratio" do
    it "returns the (inverted, when rotated) display aspect ratio" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
        .display_aspect_ratio.should eq(FFMPEG::Rational.new(16, 9))
      FFMPEG::Media.new(fixture_media_file("portrait@4k60.mp4"))
        .display_aspect_ratio.should eq(FFMPEG::Rational.new(9, 16))
    end
  end

  describe "video stream delegation" do
    it "delegates to the default video stream" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

      media.raw_sample_aspect_ratio.should eq("1:1")
      media.sample_aspect_ratio.should eq(FFMPEG::Rational.new(1))
      media.raw_display_aspect_ratio.should eq("16:9")
      media.pixel_format.should eq("yuvj420p")
      media.color_range.should eq("pc")
      media.color_space.should eq("bt709")
      media.color_primaries.should eq("bt709")
      media.color_transfer.should eq("bt709")
      media.frame_rate.should eq(FFMPEG::Rational.new(60))
      media.base_frame_rate.should eq(FFMPEG::Rational.new(60))
      media.cfr?.should be_true
      media.vfr?.should be_false
      media.frames.should eq(213)
      media.video_index.should eq(0)
      media.video_mapping_index.should eq(0)
      media.video_mapping_id.should eq("v:0")
      media.video_profile.should eq("High")
      media.video_codec_name.should eq("h264")
      media.video_bit_rate.should eq(41_401_600)
      media.video_overview.to_s.should match(
        %r{h264 \(High\) \(avc1 / 0x31637661\), yuvj420p\(pc, bt709/bt709/bt709, (progressive|unknown)\), 3840x2160 \[SAR 1:1 DAR 16:9\]}
      )
      media.video_tags.as(JSON::Any)["handler_name"].should eq("VideoHandle")
    end

    it "returns nil without video streams" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))

      media.base_frame_rate.should be_nil
      media.frame_rate.should be_nil
      media.cfr?.should be_nil
      media.vfr?.should be_nil
      media.frames.should be_nil
      media.width.should be_nil
      media.height.should be_nil
      media.raw_width.should be_nil
      media.raw_height.should be_nil
      media.resolution.should be_nil
      media.display_aspect_ratio.should be_nil
      media.sample_aspect_ratio.should be_nil
      media.video_index.should be_nil
      media.video_mapping_index.should be_nil
      media.video_mapping_id.should be_nil
      media.video_codec_name.should be_nil
      media.video_overview.should be_nil
      media.video_tags.should be_nil
    end
  end

  describe "#audio_streams" do
    it "returns the audio streams" do
      media = FFMPEG::Media.new(fixture_media_file("widescreen-multi-audio.mp4"))
      media.audio_streams.size.should be >= 1
      media.audio_streams.all?(&.audio?).should be_true
    end

    it "returns an empty array without audio streams" do
      FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4")).audio_streams.should be_empty
    end
  end

  describe "#audio_streams?" do
    it "answers based on the audio streams" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).audio_streams?.should be_true
      FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4")).audio_streams?.should be_false
    end
  end

  describe "#audio?" do
    it "returns true with only audio streams" do
      FFMPEG::Media.new(fixture_media_file("hello.wav")).audio?.should be_true
    end

    it "returns true with audio streams and still video streams" do
      FFMPEG::Media.new(fixture_media_file("napoleon.mp3")).audio?.should be_true
    end

    it "returns false with audio and moving video streams" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).audio?.should be_false
    end

    it "returns false without audio streams" do
      FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4")).audio?.should be_false
    end
  end

  describe "#silent?" do
    it "answers based on the audio streams" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).silent?.should be_false
      FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4")).silent?.should be_true
    end
  end

  describe "#default_audio_stream" do
    it "returns the default audio stream" do
      stream = FFMPEG::Media.new(fixture_media_file("widescreen-multi-audio.mp4")).default_audio_stream
      stream.should be_a(FFMPEG::Stream)
      stream.as(FFMPEG::Stream).audio?.should be_true
      stream.as(FFMPEG::Stream).default?.should be_true
    end

    it "returns nil without audio streams" do
      FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4")).default_audio_stream.should be_nil
    end
  end

  describe "audio stream delegation" do
    it "delegates to the default audio stream" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

      media.audio_index.should eq(1)
      media.audio_mapping_index.should eq(0)
      media.audio_mapping_id.should eq("a:0")
      media.audio_codec_name.should eq("aac")
      media.audio_bit_rate.should eq(192_028)
      media.audio_channels.should eq(2)
      media.audio_channel_layout.should eq("stereo")
      media.audio_sample_rate.should eq(48_000)
      media.audio_overview.should eq("aac (mp4a / 0x6134706d), 48000 Hz, stereo, fltp, 192028 bit/s")
      media.audio_tags.as(JSON::Any)["handler_name"].should eq("SoundHandle")
      media.audio_profile.should eq("LC")
    end

    it "returns nil without audio streams" do
      media = FFMPEG::Media.new(fixture_media_file("widescreen-no-audio.mp4"))

      media.audio_index.should be_nil
      media.audio_mapping_index.should be_nil
      media.audio_mapping_id.should be_nil
      media.audio_codec_name.should be_nil
      media.audio_bit_rate.should be_nil
      media.audio_channels.should be_nil
      media.audio_channel_layout.should be_nil
      media.audio_sample_rate.should be_nil
      media.audio_overview.should be_nil
      media.audio_tags.should be_nil
      media.audio_profile.should be_nil
    end
  end

  describe "#extname" do
    it "returns .mp4 for MP4 media" do
      FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4")).extname.should eq(".mp4")
    end

    it "returns .mov for QuickTime media" do
      FFMPEG::Media.new(fixture_media_file("rotated@0.mov")).extname.should eq(".mov")
    end

    it "returns .mov for old-style QuickTime media without an ftyp box" do
      media = media_with_metadata(ffprobe_json("mov,mp4,m4a,3gp,3g2,mj2"))
      media.extname.should eq(".mov")
    end

    it "returns .wav for WAV media" do
      FFMPEG::Media.new(fixture_media_file("hello.wav")).extname.should eq(".wav")
    end

    it "returns .mp3 for MP3 media" do
      FFMPEG::Media.new(fixture_media_file("napoleon.mp3")).extname.should eq(".mp3")
    end

    it "returns .mkv for a Matroska container with H.264 video named .webm" do
      FFMPEG::Media.new(fixture_media_file("mkvh264.webm")).extname.should eq(".mkv")
    end

    it "returns .webm for a WebM container with VP9 video and Opus audio" do
      FFMPEG::Media.new(fixture_media_file("landscape@smol.webm")).extname.should eq(".webm")
    end

    it "returns .mkv for a Matroska container with VP9 video and AAC audio named .webm" do
      FFMPEG::Media.new(fixture_media_file("mkvaac.webm")).extname.should eq(".mkv")
    end

    it "maps the streaming and image formats" do
      {
        "dash"      => ".mpd",
        "hls"       => ".m3u8",
        "mpegts"    => ".ts",
        "mpegtsraw" => ".ts",
        "mpegvideo" => ".mpg",
        "mpeg"      => ".mpg",
        "live_flv"  => ".flv",
        "jpeg_pipe" => ".jpg",
        "png_pipe"  => ".png",
        "webp_pipe" => ".webp",
        "tiff_pipe" => ".tiff",
        "bmp_pipe"  => ".bmp",
      }.each do |format_name, extname|
        media_with_metadata(ffprobe_json(format_name)).extname.should eq(extname)
      end
    end

    it "distinguishes ASF media by stream types" do
      video = %([{"index": 0, "codec_type": "video", "codec_name": "wmv2"}])
      audio = %([{"index": 0, "codec_type": "audio", "codec_name": "wmav2"}])

      media_with_metadata(ffprobe_json("asf", streams: video)).extname.should eq(".wmv")
      media_with_metadata(ffprobe_json("asf", streams: audio)).extname.should eq(".wma")
      media_with_metadata(ffprobe_json("asf")).extname.should eq(".asf")
    end

    it "maps the MP4 major brands" do
      {
        "qt  " => ".mov",
        "M4A " => ".m4a",
        "M4V " => ".m4v",
        "m4s " => ".m4s",
        "3g2a" => ".3g2",
        "3gp4" => ".3gp",
        "f4v " => ".f4v",
        "f4p " => ".f4p",
        "f4a " => ".f4a",
        "f4b " => ".f4b",
        "avif" => ".avif",
        "avis" => ".avif",
      }.each do |brand, extname|
        media = media_with_metadata(
          ffprobe_json("mov,mp4,m4a,3gp,3g2,mj2", tags: %({"major_brand": "#{brand}"}))
        )
        media.extname.should eq(extname)
      end
    end

    it "returns .3gp for unknown-brand MP4 media with 3GP codecs" do
      streams = %([{"index": 0, "codec_type": "video", "codec_name": "h263"}])
      media = media_with_metadata(
        ffprobe_json("mov,mp4,m4a,3gp,3g2,mj2", streams: streams, tags: %({"major_brand": "zzzz"}))
      )
      media.extname.should eq(".3gp")
    end

    it "distinguishes Ogg media by codec" do
      video = %([{"index": 0, "codec_type": "video", "codec_name": "theora"}])
      opus = %([{"index": 0, "codec_type": "audio", "codec_name": "opus"}])
      speex = %([{"index": 0, "codec_type": "audio", "codec_name": "speex"}])
      vorbis = %([{"index": 0, "codec_type": "audio", "codec_name": "vorbis"}])

      media_with_metadata(ffprobe_json("ogg", streams: video)).extname.should eq(".ogv")
      media_with_metadata(ffprobe_json("ogg", streams: opus)).extname.should eq(".opus")
      media_with_metadata(ffprobe_json("ogg", streams: speex)).extname.should eq(".spx")
      media_with_metadata(ffprobe_json("ogg", streams: vorbis)).extname.should eq(".ogg")
    end

    it "falls back to the first known muxer of the format name" do
      media_with_metadata(ffprobe_json("unknown_thing,ipod")).extname.should eq(".ipod")
      media_with_metadata(ffprobe_json("unknown_thing,also_unknown")).extname.should eq(".unknown_thing")
    end
  end

  describe "#remux" do
    context "with an output path" do
      it "remuxes the media to the output path" do
        media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
        output_path = tmp_file(basename: "remux", ext: "wav")

        status = media.remux(output_path)

        status.should be_a(FFMPEG::Transcoder::Status)
        status.success?.should be_true
        File.exists?(output_path).should be_true
        File.size(output_path).should be > 0
      end
    end

    context "without an output path" do
      it "raises for remote media" do
        media = FFMPEG::Media.new(remote_media_url("hello.wav"), load: false)

        expect_raises(ArgumentError) do
          media.remux
        end
      end

      it "remuxes the file in place" do
        path = tmp_file(basename: "inplace", ext: "wav")
        FileUtils.cp(fixture_media_file("hello.wav"), path)
        media = FFMPEG::Media.new(path)
        original_duration = media.duration

        status = media.remux

        status.success?.should be_true
        status.paths.should eq([path])
        File.exists?(path).should be_true
        media.duration.should be_close(original_duration, 0.5)
      end

      it "remuxes an incorrectly named file in place" do
        path = tmp_file(basename: "mkv", ext: "webm")
        FileUtils.cp(fixture_media_file("mkvh264.webm"), path)
        media = FFMPEG::Media.new(path)

        status = media.remux

        status.success?.should be_true
        File.exists?(path).should be_true
        File.size(path).should be > 0
      end

      it "does not modify the original file when the remux fails" do
        path = tmp_file(basename: "failing", ext: "wav")
        FileUtils.cp(fixture_media_file("hello.wav"), path)
        original_size = File.size(path)
        media = FFMPEG::Media.new(path)

        # Break ffmpeg so the copy fails.
        with_fake_ffmpeg(stderr: "boom\n", exit_code: 1) do
          status = media.remux
          status.success?.should be_false
        end

        File.size(path).should eq(original_size)
      end
    end
  end

  describe "#remux!" do
    it "remuxes the media and returns the status" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      output_path = tmp_file(basename: "remux-bang", ext: "wav")

      status = media.remux!(output_path)

      status.should be_a(FFMPEG::Transcoder::Status)
      status.success?.should be_true
    end

    it "remuxes the file in place and returns the status" do
      path = tmp_file(basename: "inplace-bang", ext: "mp4")
      FileUtils.cp(fixture_media_file("widescreen-no-audio.mp4"), path)

      status = FFMPEG::Media.new(path).remux!

      status.success?.should be_true
      File.exists?(path).should be_true
    end

    it "raises when the remux fails" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)

      with_fake_ffmpeg(stderr: "Error: boom\n", exit_code: 1) do
        expect_raises(FFMPEG::ExitError) do
          media.remux!(tmp_file(basename: "failing-bang", ext: "wav"))
        end
      end
    end
  end

  describe "#ffmpeg_execute" do
    it "executes a ffmpeg command with the media as input" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      reports = [] of FFMPEG::Reporters::Output

      status = media.ffmpeg_execute(
        ["-af", "silencedetect=d=0.5", "-f", "null", "-"],
        reporters: [FFMPEG::Reporters::Progress] of FFMPEG::Reporters::Output.class
      ) do |report|
        reports << report
      end

      status.should be_a(FFMPEG::Status)
      status.exitstatus.should eq(0)
      reports.size.should be >= 1
      reports.each(&.should(be_a(FFMPEG::Reporters::Progress)))
    end

    it "accepts inargs placed before the input" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      status = media.ffmpeg_execute(["-f", "null", "-"], inargs: ["-t", "1"])
      status.success?.should be_true
    end

    it "accepts splatted arguments" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      media.ffmpeg_execute("-f", "null", "-").success?.should be_true
    end
  end

  describe "#ffmpeg_execute!" do
    it "raises when the command fails" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))

      expect_raises(FFMPEG::ExitError) do
        media.ffmpeg_execute!(["-af", "nope", "-f", "null", "-"])
      end
    end

    it "returns the status when the command succeeds" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      media.ffmpeg_execute!(["-f", "null", "-"]).success?.should be_true
      media.ffmpeg_execute!("-f", "null", "-").success?.should be_true
    end
  end
end
