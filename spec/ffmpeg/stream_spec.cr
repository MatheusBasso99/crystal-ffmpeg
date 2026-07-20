require "../spec_helper"

private def stream_for(json : String, stderr : String = "") : FFMPEG::Stream
  FFMPEG::Stream.new(JSON.parse(json), stderr)
end

private def video_stream_json(extra : String = "") : String
  <<-JSON
    {
      "index": 0,
      "id": "0x1",
      "codec_name": "h264",
      "codec_long_name": "H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10",
      "codec_tag": "0x31637661",
      "codec_tag_string": "avc1",
      "codec_type": "video",
      "profile": "High",
      "width": 1920,
      "height": 1080,
      "coded_width": 1920,
      "coded_height": 1088,
      "sample_aspect_ratio": "1:1",
      "display_aspect_ratio": "16:9",
      "pix_fmt": "yuv420p",
      "color_range": "tv",
      "color_space": "bt709",
      "color_primaries": "bt709",
      "color_transfer": "bt709",
      "field_order": "progressive",
      "r_frame_rate": "30000/1001",
      "avg_frame_rate": "30000/1001",
      "start_time": "0.000000",
      "bit_rate": "1205959",
      "duration": "7.20",
      "nb_frames": "216",
      "disposition": {"default": 1, "attached_pic": 0},
      "tags": {"language": "eng"}#{extra}
    }
    JSON
end

private def audio_stream_json : String
  <<-JSON
    {
      "index": 1,
      "codec_name": "aac",
      "codec_tag": "0x6134706d",
      "codec_tag_string": "mp4a",
      "codec_type": "audio",
      "sample_rate": "48000",
      "sample_fmt": "fltp",
      "channels": 2,
      "channel_layout": "stereo",
      "bit_rate": "192028",
      "disposition": {"default": 0, "attached_pic": 0}
    }
    JSON
end

describe FFMPEG::Stream do
  describe "#initialize" do
    it "parses the stream attributes" do
      stream = stream_for(video_stream_json)

      stream.index.should eq(0)
      stream.id.should eq("0x1")
      stream.codec_name.should eq("h264")
      stream.codec_long_name.should eq("H.264 / AVC / MPEG-4 AVC / MPEG-4 part 10")
      stream.codec_tag.should eq("0x31637661")
      stream.codec_tag_string.should eq("avc1")
      stream.codec_type.should eq("video")
      stream.profile.should eq("High")
      stream.raw_width.should eq(1920)
      stream.raw_height.should eq(1080)
      stream.coded_width.should eq(1920)
      stream.coded_height.should eq(1088)
      stream.raw_sample_aspect_ratio.should eq("1:1")
      stream.raw_display_aspect_ratio.should eq("16:9")
      stream.pixel_format.should eq("yuv420p")
      stream.color_range.should eq("tv")
      stream.color_space.should eq("bt709")
      stream.color_primaries.should eq("bt709")
      stream.color_transfer.should eq("bt709")
      stream.field_order.should eq("progressive")
      stream.base_frame_rate.should eq(FFMPEG::Rational.new(30000, 1001))
      stream.frame_rate.should eq(FFMPEG::Rational.new(30000, 1001))
      stream.start_time.should eq(0.0)
      stream.bit_rate.should eq(1_205_959)
      stream.duration.should eq(7.2)
      stream.frames.should eq(216)
      stream.tags.should eq(JSON.parse(%({"language": "eng"})))
      stream.metadata["codec_name"].should eq("h264")
    end

    it "defaults missing numeric attributes to zero, like Ruby's nil.to_i" do
      stream = stream_for(%({"index": 3, "codec_type": "audio"}))

      stream.sample_rate.should eq(0)
      stream.bit_rate.should eq(0)
      stream.duration.should eq(0.0)
      stream.start_time.should eq(0.0)
      stream.frames.should eq(0)
      stream.channels.should be_nil
      stream.channel_layout.should be_nil
    end

    it "ignores 0/0 frame rates" do
      stream = stream_for(%({"index": 0, "codec_type": "video", "r_frame_rate": "0/0", "avg_frame_rate": "0/0"}))

      stream.base_frame_rate.should be_nil
      stream.frame_rate.should be_nil
    end
  end

  describe "#supported?" do
    it "returns true when the ffprobe stderr has no unsupported-codec line for the stream" do
      stdout = read_fixture_file("outputs", "ffprobe-unsupported-audio-stdout.txt")
      stderr = read_fixture_file("outputs", "ffprobe-unsupported-audio-stderr.txt")
      streams = JSON.parse(stdout)["streams"].as_a.map { |json| FFMPEG::Stream.new(json, stderr) }

      streams[0].supported?.should be_true
      streams[0].unsupported?.should be_false
      streams[1].supported?.should be_false
      streams[1].unsupported?.should be_true
    end

    it "matches every unsupported stream index" do
      stdout = read_fixture_file("outputs", "ffprobe-unsupported-audio-and-video-stdout.txt")
      stderr = read_fixture_file("outputs", "ffprobe-unsupported-audio-and-video-stderr.txt")
      streams = JSON.parse(stdout)["streams"].as_a.map { |json| FFMPEG::Stream.new(json, stderr) }

      streams.none?(&.supported?).should be_true
    end
  end

  describe "#video? / #audio? / #av?" do
    it "answers based on the codec type" do
      video = stream_for(video_stream_json)
      audio = stream_for(audio_stream_json)
      data = stream_for(%({"index": 2, "codec_type": "data"}))

      video.video?.should be_true
      video.audio?.should be_false
      video.av?.should be_true

      audio.video?.should be_false
      audio.audio?.should be_true
      audio.av?.should be_true

      data.av?.should be_false
    end
  end

  describe "#default?" do
    it "answers based on the disposition" do
      stream_for(video_stream_json).default?.should be_true
      stream_for(audio_stream_json).default?.should be_false
      stream_for(%({"index": 0})).default?.should be_false
    end
  end

  describe "#attached_pic?" do
    it "answers based on the disposition" do
      stream_for(video_stream_json).attached_pic?.should be_false
      stream_for(%({"index": 0, "disposition": {"attached_pic": 1}})).attached_pic?.should be_true
    end
  end

  describe "#rotation" do
    it "returns nil without rotation metadata" do
      stream_for(video_stream_json).rotation.should be_nil
    end

    it "reads the rotate tag" do
      stream = stream_for(%({"index": 0, "codec_type": "video", "tags": {"rotate": "90"}}))
      stream.rotation.should eq(90)
      stream.rotated?.should be_true
    end

    it "normalizes display matrix side data rotations" do
      {-90 => 90, 90 => 270, 180 => 180, -180 => 180, -270 => 90}.each do |raw, expected|
        stream = stream_for(<<-JSON)
          {"index": 0, "codec_type": "video",
           "side_data_list": [{"side_data_type": "Display Matrix", "rotation": #{raw}}]}
          JSON
        stream.rotation.should eq(expected)
      end
    end

    it "ignores side data without a display matrix" do
      stream = stream_for(
        %({"index": 0, "codec_type": "video", "side_data_list": [{"side_data_type": "Something else"}]})
      )
      stream.rotation.should be_nil

      stream = stream_for(
        %({"index": 0, "codec_type": "video", "side_data_list": [{"side_data_type": "Display Matrix"}]})
      )
      stream.rotation.should be_nil
    end
  end

  describe "#rotated?" do
    it "is true only for sideways rotations" do
      stream_for(%({"index": 0, "tags": {"rotate": "90"}})).rotated?.should be_true
      stream_for(%({"index": 0, "tags": {"rotate": "270"}})).rotated?.should be_true
      stream_for(%({"index": 0, "tags": {"rotate": "180"}})).rotated?.should be_false
      stream_for(%({"index": 0, "tags": {"rotate": "0"}})).rotated?.should be_false
    end
  end

  describe "#width / #height" do
    it "returns the raw dimensions when not rotated" do
      stream = stream_for(video_stream_json)
      stream.width.should eq(1920)
      stream.height.should eq(1080)
    end

    it "swaps the dimensions when rotated sideways" do
      stream = stream_for(
        %({"index": 0, "codec_type": "video", "width": 1920, "height": 1080, "tags": {"rotate": "90"}})
      )
      stream.width.should eq(1080)
      stream.height.should eq(1920)
    end
  end

  describe "#resolution" do
    it "returns WIDTHxHEIGHT" do
      stream_for(video_stream_json).resolution.should eq("1920x1080")
    end

    it "returns nil without dimensions" do
      stream_for(audio_stream_json).resolution.should be_nil
    end
  end

  describe "#portrait? / #landscape?" do
    it "answers based on the rotation-corrected dimensions" do
      landscape = stream_for(video_stream_json)
      landscape.landscape?.should be_true
      landscape.portrait?.should be_false

      portrait = stream_for(%({"index": 0, "codec_type": "video", "width": 1080, "height": 1920}))
      portrait.portrait?.should be_true
      portrait.landscape?.should be_false
    end

    it "uses the rotation to disambiguate square streams" do
      square = stream_for(%({"index": 0, "codec_type": "video", "width": 512, "height": 512}))
      square.landscape?.should be_true
      square.portrait?.should be_false

      rotated = stream_for(
        %({"index": 0, "codec_type": "video", "width": 512, "height": 512, "tags": {"rotate": "90"}})
      )
      rotated.portrait?.should be_true
      rotated.landscape?.should be_false
    end

    it "returns false without dimensions" do
      audio = stream_for(audio_stream_json)
      audio.portrait?.should be_false
      audio.landscape?.should be_false
    end
  end

  describe "#display_aspect_ratio" do
    it "parses the reported display aspect ratio" do
      stream_for(video_stream_json).display_aspect_ratio.should eq(FFMPEG::Rational.new(16, 9))
    end

    it "inverts the ratio when rotated sideways" do
      stream = stream_for(<<-JSON)
        {"index": 0, "codec_type": "video", "width": 1920, "height": 1080,
         "display_aspect_ratio": "16:9", "tags": {"rotate": "90"}}
        JSON
      stream.display_aspect_ratio.should eq(FFMPEG::Rational.new(9, 16))
    end

    it "falls back to the dimensions" do
      stream = stream_for(%({"index": 0, "codec_type": "video", "width": 1280, "height": 720}))
      stream.display_aspect_ratio.should eq(FFMPEG::Rational.new(16, 9))
    end

    it "ignores unusable reported ratios" do
      stream = stream_for(
        %({"index": 0, "codec_type": "video", "width": 1280, "height": 720, "display_aspect_ratio": "0:1"})
      )
      stream.display_aspect_ratio.should eq(FFMPEG::Rational.new(16, 9))
    end

    it "returns nil without dimensions" do
      stream_for(audio_stream_json).display_aspect_ratio.should be_nil
    end
  end

  describe "#sample_aspect_ratio" do
    it "parses the reported sample aspect ratio" do
      stream = stream_for(%({"index": 0, "codec_type": "video", "sample_aspect_ratio": "2:3"}))
      stream.sample_aspect_ratio.should eq(FFMPEG::Rational.new(2, 3))
    end

    it "inverts the ratio when rotated sideways" do
      stream = stream_for(
        %({"index": 0, "codec_type": "video", "sample_aspect_ratio": "2:3", "tags": {"rotate": "270"}})
      )
      stream.sample_aspect_ratio.should eq(FFMPEG::Rational.new(3, 2))
    end

    it "defaults to 1/1" do
      stream_for(audio_stream_json).sample_aspect_ratio.should eq(FFMPEG::Rational.new(1))
    end
  end

  describe "#cfr? / #vfr?" do
    it "is CFR when the average matches the base frame rate" do
      stream = stream_for(video_stream_json)
      stream.cfr?.should be_true
      stream.vfr?.should be_false
    end

    it "is VFR when the average deviates beyond the tolerance" do
      stream = stream_for(
        %({"index": 0, "codec_type": "video", "r_frame_rate": "30/1", "avg_frame_rate": "15/1"})
      )
      stream.vfr?.should be_true
      stream.cfr?.should be_false
    end

    it "is not VFR without frame rates or with a zero average" do
      stream_for(%({"index": 0, "codec_type": "video"})).vfr?.should be_false
      stream_for(
        %({"index": 0, "codec_type": "video", "r_frame_rate": "30/1", "avg_frame_rate": "0/1"})
      ).vfr?.should be_false
    end

    it "is neither CFR nor VFR for audio streams" do
      audio = stream_for(audio_stream_json)
      audio.cfr?.should be_false
      audio.vfr?.should be_false
    end
  end

  describe "#overview" do
    it "describes video streams" do
      stream_for(video_stream_json).overview.should eq(
        "h264 (High) (avc1 / 0x31637661), yuv420p(tv, bt709/bt709/bt709, progressive), " \
        "1920x1080 [SAR 1:1 DAR 16:9]"
      )
    end

    it "describes video streams with unknown color metadata" do
      stream = stream_for(
        %({"index": 0, "codec_type": "video", "codec_name": "vp9", "width": 640, "height": 360})
      )
      stream.overview.should eq(
        "vp9 () ( / ), (unknown, unknown/unknown/unknown, unknown), 640x360 [SAR  DAR ]"
      )
    end

    it "describes audio streams" do
      stream_for(audio_stream_json).overview.should eq(
        "aac (mp4a / 0x6134706d), 48000 Hz, stereo, fltp, 192028 bit/s"
      )
    end

    it "is nil for other stream types" do
      stream_for(%({"index": 2, "codec_type": "data"})).overview.should be_nil
    end
  end
end
