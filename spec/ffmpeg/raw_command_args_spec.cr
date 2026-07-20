require "../spec_helper"

describe FFMPEG::RawCommandArgs do
  describe ".compose" do
    it "executes the block with the arguments as default receiver" do
      args = FFMPEG::RawCommandArgs.compose do
        video_codec_name "libx264"
        audio_codec_name "aac"
      end

      args.to_a.should eq(["-c:v", "libx264", "-c:a", "aac"])
      args.to_s.should eq("-c:v libx264 -c:a aac")
    end

    it "also yields the arguments for explicit-receiver calls" do
      args = FFMPEG::RawCommandArgs.compose do |raw|
        raw.arg("threads", 2)
      end
      args.to_a.should eq(["-threads", "2"])
    end
  end

  describe ".format_flags" do
    it "joins flags with a pipe" do
      FFMPEG::RawCommandArgs.format_flags(["fast", "superfast"]).should eq("fast|superfast")
    end

    it "returns an empty string for nil" do
      FFMPEG::RawCommandArgs.format_flags(nil).should eq("")
    end

    it "escapes special characters unless disabled" do
      FFMPEG::RawCommandArgs.format_flags(["a=b"]).should eq("'a=b'")
      FFMPEG::RawCommandArgs.format_flags(["a=b"], escape: false).should eq("a=b")
    end

    it "accepts a custom separator" do
      FFMPEG::RawCommandArgs.format_flags(["a", "b"], separator: "+").should eq("a+b")
    end
  end

  describe ".format_kwargs" do
    it "formats key-value pairs" do
      FFMPEG::RawCommandArgs.format_kwargs({"bit_rate" => "128k", "profile" => "high"})
        .should eq("bit_rate=128k:profile=high")
    end

    it "returns an empty string for nil" do
      FFMPEG::RawCommandArgs.format_kwargs(nil).should eq("")
    end

    it "drops nil values and formats arrays as flags" do
      FFMPEG::RawCommandArgs.format_kwargs({"a" => nil, "b" => ["x", "y"], "c" => 1})
        .should eq("b=x|y:c=1")
    end

    it "escapes special characters in values" do
      FFMPEG::RawCommandArgs.format_kwargs({"expr" => "gte(t)"}).should eq("expr=gte(t)")
      FFMPEG::RawCommandArgs.format_kwargs({"expr" => "gte(t,n)"}).should eq("expr='gte(t,n)'")
      FFMPEG::RawCommandArgs.format_kwargs({"expr" => "a:b"}).should eq("expr='a:b'")
      FFMPEG::RawCommandArgs.format_kwargs({"expr" => "a'b"}).should eq(%(expr='a\\'b'))
      FFMPEG::RawCommandArgs.format_kwargs({"expr" => "a\\b"}).should eq(%(expr='a\\\\b'))
      FFMPEG::RawCommandArgs.format_kwargs({"expr" => "a:b"}, escape: false).should eq("expr=a:b")
    end

    it "accepts a custom separator" do
      FFMPEG::RawCommandArgs.format_kwargs({"a" => 1, "b" => 2}, separator: ",").should eq("a=1,b=2")
    end
  end

  describe "#arg" do
    it "adds a flag without a value" do
      FFMPEG::RawCommandArgs.compose { arg("vn") }.to_a.should eq(["-vn"])
    end

    it "adds an argument with a value" do
      FFMPEG::RawCommandArgs.compose { arg("c:v", "libx264") }.to_a.should eq(["-c:v", "libx264"])
    end

    it "formats hash values as kwargs" do
      FFMPEG::RawCommandArgs.compose { arg("x", {"a" => 1, "b" => 2}) }
        .to_a.should eq(["-x", "a=1:b=2"])
    end

    it "formats array values as flags" do
      FFMPEG::RawCommandArgs.compose { arg("x", ["a", "b"]) }.to_a.should eq(["-x", "a|b"])
    end

    it "formats boolean values" do
      FFMPEG::RawCommandArgs.compose { arg("x", false) }.to_a.should eq(["-x", "false"])
    end
  end

  describe "#stream_arg" do
    it "prefers the stream ID" do
      FFMPEG::RawCommandArgs.compose { stream_arg("c", "libx264", stream_id: "v:0") }
        .to_a.should eq(["-c:v:0", "libx264"])
    end

    it "combines stream type and index" do
      FFMPEG::RawCommandArgs.compose { stream_arg("c", "libx264", stream_type: "v", stream_index: 0) }
        .to_a.should eq(["-c:v:0", "libx264"])
    end

    it "accepts a stream type alone" do
      FFMPEG::RawCommandArgs.compose { stream_arg("c", "libx264", stream_type: "v") }
        .to_a.should eq(["-c:v", "libx264"])
    end

    it "accepts a stream index alone" do
      FFMPEG::RawCommandArgs.compose { stream_arg("c", "libx264", stream_index: 1) }
        .to_a.should eq(["-c:1", "libx264"])
    end

    it "falls back to a plain argument" do
      FFMPEG::RawCommandArgs.compose { stream_arg("c", "copy") }.to_a.should eq(["-c", "copy"])
    end
  end

  describe "#raw_arg" do
    it "adds verbatim arguments" do
      FFMPEG::RawCommandArgs.compose do
        raw_arg "-vn"
        raw_arg "-an"
      end.to_a.should eq(["-vn", "-an"])
    end
  end

  describe "#map" do
    it "maps a stream ID" do
      FFMPEG::RawCommandArgs.compose { map("v:0") }.to_a.should eq(["-map", "v:0"])
    end

    it "ignores nil stream IDs" do
      FFMPEG::RawCommandArgs.compose { map(nil) }.to_a.should be_empty
      FFMPEG::RawCommandArgs.compose do
        map(nil) { video_codec_name "libx264" }
      end.to_a.should be_empty
    end

    it "executes the block right after the map argument" do
      args = FFMPEG::RawCommandArgs.compose do
        map "v:0" do
          video_codec_name "libx264"
        end
      end
      args.to_a.should eq(["-map", "v:0", "-c:v", "libx264"])
    end
  end

  describe "#filter / #filters" do
    it "adds a single filter" do
      args = FFMPEG::RawCommandArgs.compose do
        filter FFMPEG::Filters.scale(width: -2, height: 1080)
      end
      args.to_a.should eq(["-filter:v", "scale=w=-2:h=1080"])
    end

    it "chains filters per stream type" do
      args = FFMPEG::RawCommandArgs.compose do
        filters FFMPEG::Filters.scale(width: -2, height: 1080),
          FFMPEG::Filters.fps(24),
          FFMPEG::Filters.silence_detect
      end
      args.to_a.should eq(["-filter:v", "scale=w=-2:h=1080,fps=24", "-filter:a", "silencedetect"])
    end

    it "drops nil filters" do
      FFMPEG::RawCommandArgs.compose { filters(nil, FFMPEG::Filters.fps(24)) }
        .to_a.should eq(["-filter:v", "fps=24"])
    end

    it "targets a stream index" do
      args = FFMPEG::RawCommandArgs.compose do
        filter FFMPEG::Filters.fps(24), stream_index: 1
      end
      args.to_a.should eq(["-filter:v:1", "fps=24"])
    end
  end

  describe "#bitstream_filter / #bitstream_filters" do
    it "adds bitstream filters per stream type" do
      args = FFMPEG::RawCommandArgs.compose do
        bitstream_filters FFMPEG::Filter.new(:video, "h264_mp4toannexb"),
          FFMPEG::Filter.new(:audio, "aac_adtstoasc")
      end
      args.to_a.should eq(["-bsf:v", "h264_mp4toannexb", "-bsf:a", "aac_adtstoasc"])
    end

    it "adds a single bitstream filter" do
      args = FFMPEG::RawCommandArgs.compose do
        bitstream_filter FFMPEG::Filter.new(:video, "h264_mp4toannexb")
      end
      args.to_a.should eq(["-bsf:v", "h264_mp4toannexb"])
    end
  end

  describe "#filter_complex" do
    it "joins the filters with semicolons" do
      split = FFMPEG::Filters.split(2).with_output_links("v0", "v1")
      args = FFMPEG::RawCommandArgs.compose do
        filter_complex split, "[v0]scale=w=-2:h=720[s0]", nil
      end
      args.to_a.should eq(["-filter_complex", "split=2[v0][v1];[v0]scale=w=-2:h=720[s0]"])
    end
  end

  describe "the named DSL methods" do
    it "map to their ffmpeg flags" do
      args = FFMPEG::RawCommandArgs.compose do
        format_name "dash"
        muxing_flags "+faststart+frag_keyframe"
        buffer_size "64k"
        duration 10
        segment_duration 2
        constant_rate_factor 23
        video_codec_name "libx264"
        video_bit_rate "6M"
        min_video_bit_rate "128k"
        max_video_bit_rate "8M"
        video_preset "fast"
        video_profile "high"
        video_quality 2
        video_sync "cfr"
        frame_rate 30
        pixel_format "yuv420p"
        resolution "1920x1080"
        aspect_ratio "16:9"
        force_keyframes "expr:gte(t,n_forced*2)"
        min_keyframe_interval 48
        max_keyframe_interval 48
        scene_change_threshold 0
        audio_codec_name "aac"
        audio_bit_rate "128k"
        audio_sample_rate 44_100
        audio_channels 2
        audio_preset "aac_low"
        audio_profile "aac_low"
        audio_quality 2
        audio_sync 1
      end

      args.to_a.should eq([
        "-f", "dash",
        "-movflags", "+faststart+frag_keyframe",
        "-bufsize", "64k",
        "-t", "10",
        "-seg_duration", "2",
        "-crf", "23",
        "-c:v", "libx264",
        "-b:v", "6M",
        "-minrate", "128k",
        "-maxrate", "8M",
        "-preset:v", "fast",
        "-profile:v", "high",
        "-q:v", "2",
        "-vsync", "cfr",
        "-r", "30",
        "-pix_fmt", "yuv420p",
        "-s", "1920x1080",
        "-aspect:v", "16:9",
        "-force_key_frames", "expr:gte(t,n_forced*2)",
        "-keyint_min", "48",
        "-g", "48",
        "-sc_threshold", "0",
        "-c:a", "aac",
        "-b:a", "128k",
        "-ar", "44100",
        "-ac", "2",
        "-preset:a", "aac_low",
        "-profile:a", "aac_low",
        "-q:a", "2",
        "-async", "1",
      ])
    end

    it "accept stream targeting" do
      args = FFMPEG::RawCommandArgs.compose do
        video_codec_name "libx264", stream_index: 0
        audio_bit_rate "128k", stream_index: 1
        constant_rate_factor 23, stream_id: "v:0"
        video_profile "high", stream_id: "v:1"
      end
      args.to_a.should eq([
        "-c:v:0", "libx264",
        "-b:a:1", "128k",
        "-crf:v:0", "23",
        "-profile:v:1", "high",
      ])
    end
  end

  describe "the method_missing fall-through" do
    it "turns unknown calls into arguments" do
      args = FFMPEG::RawCommandArgs.compose do
        use_timeline 1
        avoid_negative_ts "make_zero"
        vn
      end
      args.to_a.should eq(["-use_timeline", "1", "-avoid_negative_ts", "make_zero", "-vn"])
    end
  end

  describe "#context" do
    it "never matches without a context" do
      args = FFMPEG::RawCommandArgs.compose do
        context(:retry) { raw_arg "-should_not_appear" }
      end
      args.to_a.should be_empty
    end

    it "matches symbol keys against the context" do
      context = FFMPEG::RawCommandArgs::Context{:retry => true}
      args = FFMPEG::RawCommandArgs.compose(context: context) do
        context(:retry) { raw_arg "-retried" }
        context(:missing) { raw_arg "-should_not_appear" }
      end
      args.to_a.should eq(["-retried"])
    end

    it "matches hash subsets against the context" do
      context = FFMPEG::RawCommandArgs::Context{:attempts => 2, :retry => true}
      args = FFMPEG::RawCommandArgs.compose(context: context) do
        context(FFMPEG::RawCommandArgs::Context{:attempts => 2}) { raw_arg "-second" }
        context(FFMPEG::RawCommandArgs::Context{:attempts => 3}) { raw_arg "-should_not_appear" }
      end
      args.to_a.should eq(["-second"])
    end
  end

  describe "#use" do
    it "raises on a plain RawCommandArgs (composables are media-aware)" do
      expect_raises(FFMPEG::Error, /media-aware/) do
        FFMPEG::RawCommandArgs.compose do
          use FFMPEG::CommandArgs::NetworkStreaming
        end
      end
    end
  end
end
