require "../spec_helper"

private def media_with_rates(
  video_bit_rate : Int64? = nil,
  audio_bit_rate : Int64? = nil,
  frame_rate : String? = nil,
  audio_sample_rate : Int32? = nil,
  audio_channels : Int32? = nil,
) : FFMPEG::Media
  video = String.build do |json|
    json << %({"index": 0, "codec_type": "video", "codec_name": "h264")
    json << %(, "bit_rate": ") << video_bit_rate << %(") if video_bit_rate
    if frame_rate
      json << %(, "r_frame_rate": ") << frame_rate << %(")
      json << %(, "avg_frame_rate": ") << frame_rate << %(")
    end
    json << '}'
  end
  audio = String.build do |json|
    json << %({"index": 1, "codec_type": "audio", "codec_name": "aac")
    json << %(, "bit_rate": ") << audio_bit_rate << %(") if audio_bit_rate
    json << %(, "sample_rate": ") << audio_sample_rate << %(") if audio_sample_rate
    json << %(, "channels": ) << audio_channels if audio_channels
    json << '}'
  end
  media_with_metadata(ffprobe_json("mov,mp4,m4a,3gp,3g2,mj2", streams: "[#{video}, #{audio}]"))
end

describe FFMPEG::CommandArgs do
  describe ".compose" do
    it "composes media-aware arguments" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))

      args = FFMPEG::CommandArgs.compose(media) do
        map media.video_mapping_id do
          video_codec_name "libx264"
          frame_rate 30
        end
      end

      args.media.should be(media)
      args.to_a.should eq(["-map", "v:0", "-c:v", "libx264", "-r", "30"])
    end
  end

  describe "#frame_rate" do
    it "keeps the target when the source rate is higher" do
      media = media_with_rates(frame_rate: "60/1")
      FFMPEG::CommandArgs.compose(media, &.frame_rate(30)).to_a.should eq(["-r", "30"])
    end

    it "snaps to the closest standard rate when the source is lower" do
      media = media_with_rates(frame_rate: "23/1")
      FFMPEG::CommandArgs.compose(media, &.frame_rate(30)).to_a.should eq(["-r", "24"])
    end

    it "keeps the target without a source frame rate" do
      media = media_with_rates
      FFMPEG::CommandArgs.compose(media, &.frame_rate(30)).to_a.should eq(["-r", "30"])
    end

    it "keeps the target when the source rate is zero" do
      media = media_with_rates(frame_rate: "0/1")
      FFMPEG::CommandArgs.compose(media, &.frame_rate(30)).to_a.should eq(["-r", "30"])
    end

    it "ignores nil targets" do
      media = media_with_rates(frame_rate: "60/1")
      FFMPEG::CommandArgs.compose(media, &.frame_rate(nil)).to_a.should be_empty
    end
  end

  describe "#video_bit_rate" do
    it "clamps to the source video bit rate" do
      media = media_with_rates(video_bit_rate: 1_000_000)
      FFMPEG::CommandArgs.compose(media, &.video_bit_rate("6M")).to_a.should eq(["-b:v", "1000k"])
    end

    it "keeps lower targets" do
      media = media_with_rates(video_bit_rate: 10_000_000)
      FFMPEG::CommandArgs.compose(media, &.video_bit_rate("6M")).to_a.should eq(["-b:v", "6000k"])
    end

    it "supports stream targeting and nil targets" do
      media = media_with_rates(video_bit_rate: 1_000_000)
      FFMPEG::CommandArgs.compose(media) do |args|
        args.video_bit_rate("6M", stream_index: 0)
        args.video_bit_rate(nil)
      end.to_a.should eq(["-b:v:0", "1000k"])
    end
  end

  describe "#min_video_bit_rate / #max_video_bit_rate" do
    it "clamps to the source video bit rate" do
      media = media_with_rates(video_bit_rate: 1_000_000)
      FFMPEG::CommandArgs.compose(media) do
        min_video_bit_rate "2M"
        max_video_bit_rate "8M"
      end.to_a.should eq(["-minrate", "1000k", "-maxrate", "1000k"])
    end

    it "ignores nil targets" do
      media = media_with_rates(video_bit_rate: 1_000_000)
      FFMPEG::CommandArgs.compose(media) do
        min_video_bit_rate nil
        max_video_bit_rate nil
      end.to_a.should be_empty
    end
  end

  describe "#audio_bit_rate" do
    it "clamps to the source audio bit rate" do
      media = media_with_rates(audio_bit_rate: 96_000)
      FFMPEG::CommandArgs.compose(media, &.audio_bit_rate("128k")).to_a.should eq(["-b:a", "96k"])
    end

    it "ignores nil targets" do
      media = media_with_rates(audio_bit_rate: 96_000)
      FFMPEG::CommandArgs.compose(media, &.audio_bit_rate(nil)).to_a.should be_empty
    end
  end

  describe "#audio_sample_rate" do
    it "keeps the target when the source rate is higher" do
      media = media_with_rates(audio_sample_rate: 96_000)
      FFMPEG::CommandArgs.compose(media, &.audio_sample_rate(48_000)).to_a.should eq(["-ar", "48000"])
    end

    it "snaps to the closest standard rate when the source is lower" do
      media = media_with_rates(audio_sample_rate: 22_050)
      FFMPEG::CommandArgs.compose(media, &.audio_sample_rate(48_000)).to_a.should eq(["-ar", "22050"])
    end

    it "keeps the target without a source rate and ignores nil targets" do
      media = media_with_rates
      FFMPEG::CommandArgs.compose(media, &.audio_sample_rate(48_000)).to_a.should eq(["-ar", "48000"])
      FFMPEG::CommandArgs.compose(media, &.audio_sample_rate(nil)).to_a.should be_empty
    end
  end

  describe "#audio_channels" do
    it "clamps to the source channel count" do
      media = media_with_rates(audio_channels: 1)
      FFMPEG::CommandArgs.compose(media, &.audio_channels(2)).to_a.should eq(["-ac", "1"])
    end

    it "keeps lower targets" do
      media = media_with_rates(audio_channels: 6)
      FFMPEG::CommandArgs.compose(media, &.audio_channels(2)).to_a.should eq(["-ac", "2"])
    end

    it "keeps the target without source channels and ignores nil targets" do
      media = media_with_rates
      FFMPEG::CommandArgs.compose(media, &.audio_channels(2)).to_a.should eq(["-ac", "2"])
      FFMPEG::CommandArgs.compose(media, &.audio_channels(nil)).to_a.should be_empty
    end
  end

  describe "#adjusted_video_bit_rate" do
    it "accepts integer and k/M string targets" do
      media = media_with_rates(video_bit_rate: 1_000_000)
      args = FFMPEG::CommandArgs.new(media)

      args.adjusted_video_bit_rate(500_000).should eq("500k")
      args.adjusted_video_bit_rate("2M").should eq("1000k")
      args.adjusted_video_bit_rate("500k").should eq("500k")
    end

    it "treats missing and non-positive rates as absent" do
      args = FFMPEG::CommandArgs.new(media_with_rates)
      args.adjusted_video_bit_rate("2M").should eq("2000k")
      args.adjusted_video_bit_rate(0).should eq("0k")
    end

    it "raises on malformed string targets" do
      args = FFMPEG::CommandArgs.new(media_with_rates)

      expect_raises(ArgumentError, /unknown bit rate format/i) do
        args.adjusted_video_bit_rate("banana")
      end
      expect_raises(ArgumentError, /unknown bit rate format/i) do
        args.adjusted_video_bit_rate("0k")
      end
    end
  end

  describe "#adjusted_audio_bit_rate" do
    it "clamps to the source audio bit rate" do
      args = FFMPEG::CommandArgs.new(media_with_rates(audio_bit_rate: 96_000))
      args.adjusted_audio_bit_rate("128k").should eq("96k")
    end
  end

  describe "#use" do
    it "executes composable blocks against the media-aware arguments" do
      composable = FFMPEG::CommandArgs::Composable.new
        .compose(:h264, &.video_codec_name("libx264"))
        .compose(:aac, &.audio_codec_name("aac"))

      media = media_with_rates

      FFMPEG::CommandArgs.compose(media) do
        use composable
      end.to_a.should eq(["-c:v", "libx264", "-c:a", "aac"])

      FFMPEG::CommandArgs.compose(media) do
        use composable, only: :h264
      end.to_a.should eq(["-c:v", "libx264"])

      FFMPEG::CommandArgs.compose(media) do
        use composable, except: [:h264]
      end.to_a.should eq(["-c:a", "aac"])
    end

    it "registers blocks under random names when none is given" do
      composable = FFMPEG::CommandArgs::Composable.new.compose(&.raw_arg("-anonymous"))
      composable.blocks.size.should eq(1)

      FFMPEG::CommandArgs.compose(media_with_rates) do
        use composable
      end.to_a.should eq(["-anonymous"])
    end
  end
end
