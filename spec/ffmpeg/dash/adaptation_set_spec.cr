require "../../spec_helper"

private def video_adaptation_set : FFMPEG::DASH::AdaptationSet
  FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd")).adaptation_sets[0]
end

private def audio_adaptation_set : FFMPEG::DASH::AdaptationSet
  FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd")).adaptation_sets[1]
end

describe FFMPEG::DASH::AdaptationSet do
  describe "attributes" do
    it "exposes the adaptation set attributes" do
      set = video_adaptation_set

      set.id.should eq(0)
      set.par.should eq("16:9")
      set.lang.should be_nil
      set.content_type.should eq("video")
      set.max_width.should eq(1920)
      set.max_height.should eq(1080)
      set.frame_rate.should eq(FFMPEG::Rational.new(30))
      set.manifest.should be_a(FFMPEG::DASH::Manifest)
    end

    it "returns nil for missing attributes" do
      set = audio_adaptation_set

      set.par.should be_nil
      set.max_width.should be_nil
      set.max_height.should be_nil
      set.frame_rate.should be_nil
    end
  end

  describe "#representations" do
    it "returns the representations" do
      video_adaptation_set.representations.map(&.id).should eq([0, 1])
      audio_adaptation_set.representations.map(&.id).should eq([2])
    end
  end

  describe "#base_url= / #segment_query=" do
    it "propagates to every representation" do
      set = video_adaptation_set
      set.base_url = "https://cdn.example.com/"
      set.segment_query = "v=1"

      set.representations.each do |representation|
        representation.base_url.should eq("https://cdn.example.com/")
      end
      set.node.to_xml.should contain(".m4s?v=1")
    end
  end

  describe "#to_m3u8mt" do
    it "builds an EXT-X-MEDIA tag" do
      audio_adaptation_set.to_m3u8mt(group_id: "audio").should eq(
        %(#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="und",LANGUAGE="und",) +
        %(DEFAULT=YES,AUTOSELECT=YES,URI="stream2.m3u8")
      )
    end

    it "honors the default and autoselect flags" do
      audio_adaptation_set.to_m3u8mt(default: false, autoselect: false).should eq(
        %(#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="und",LANGUAGE="und",) +
        %(DEFAULT=NO,AUTOSELECT=NO,URI="stream2.m3u8")
      )
    end

    it "resolves the URI against the base URL" do
      set = audio_adaptation_set
      set.base_url = "https://cdn.example.com/media/"
      set.to_m3u8mt.to_s.should contain(%(URI="https://cdn.example.com/media/stream2.m3u8"))
    end

    it "returns nil for non-audio/video content" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="text"><Representation id="9"/></AdaptationSet>) +
        %(</Period></MPD>)
      )
      manifest.adaptation_sets.first.to_m3u8mt.should be_nil
    end

    it "returns nil without representations" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="audio"/>) +
        %(</Period></MPD>)
      )
      manifest.adaptation_sets.first.to_m3u8mt.should be_nil
    end
  end
end
