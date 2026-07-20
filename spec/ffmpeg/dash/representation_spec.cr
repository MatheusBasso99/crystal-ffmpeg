require "../../spec_helper"

private def video_representation : FFMPEG::DASH::Representation
  FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd"))
    .adaptation_sets[0].representations[0]
end

private def audio_representation : FFMPEG::DASH::Representation
  FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd"))
    .adaptation_sets[1].representations[0]
end

describe FFMPEG::DASH::Representation do
  describe "attributes" do
    it "exposes the representation attributes" do
      representation = video_representation

      representation.id.should eq(0)
      representation.mime_type.should eq("video/mp4")
      representation.codecs.should eq("avc1.640028")
      representation.bandwidth.should eq(2_500_000)
      representation.sar.should eq("1:1")
      representation.width.should eq(1920)
      representation.height.should eq(1080)
      representation.resolution.should eq("1920x1080")
      representation.manifest.should be_a(FFMPEG::DASH::Manifest)
      representation.adaptation_set.content_type.should eq("video")
    end

    it "returns nil resolution without dimensions" do
      audio_representation.resolution.should be_nil
    end
  end

  describe "#segment_template" do
    it "returns the segment template" do
      video_representation.segment_template.as(FFMPEG::DASH::SegmentTemplate)
        .timescale.should eq(90_000)
    end
  end

  describe "#base_url / #base_url=" do
    it "defaults to nil" do
      video_representation.base_url.should be_nil
    end

    it "inserts a BaseURL element in schema order" do
      representation = video_representation
      representation.base_url = "https://cdn.example.com/"

      representation.base_url.should eq("https://cdn.example.com/")
      xml = representation.node.to_xml
      xml.index("<BaseURL>").as(Int32).should be < xml.index("<SegmentTemplate").as(Int32)
    end

    it "replaces existing BaseURL elements" do
      representation = video_representation
      representation.base_url = "https://one.example.com/"
      representation.base_url = "https://two.example.com/"

      representation.node.to_xml.scan(/<BaseURL>/).size.should eq(1)
      representation.base_url.should eq("https://two.example.com/")
    end

    it "removes the BaseURL element with nil" do
      representation = video_representation
      representation.base_url = "https://one.example.com/"
      representation.base_url = nil

      representation.base_url.should be_nil
      representation.node.to_xml.should_not contain("<BaseURL>")
    end

    it "appends the BaseURL element when no later sibling exists" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="audio"><Representation id="0"/></AdaptationSet>) +
        %(</Period></MPD>)
      )
      representation = manifest.adaptation_sets.first.representations.first
      representation.base_url = "https://cdn.example.com/"
      representation.base_url.should eq("https://cdn.example.com/")
    end
  end

  describe "#to_ranges" do
    it "returns the segment ranges in seconds" do
      video_representation.to_ranges.should eq([
        0.0..3.0,
        3.0..6.0,
        9.0..10.1,
      ])
    end

    it "returns nil without a segment template" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="audio"><Representation id="0"/></AdaptationSet>) +
        %(</Period></MPD>)
      )
      manifest.adaptation_sets.first.representations.first.to_ranges.should be_nil
    end
  end

  describe "#to_m3u8" do
    it "builds a HLS media playlist" do
      video_representation.to_m3u8.should eq(<<-M3U8)
        #EXTM3U
        #EXT-X-VERSION:6
        #EXT-X-TARGETDURATION:3
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXT-X-MAP:URI="init-stream0.m4s"
        #EXTINF:3.0,
        chunk-stream0-00001.m4s
        #EXTINF:3.0,
        chunk-stream0-00002.m4s
        #EXTINF:1.1,
        chunk-stream0-00003.m4s
        #EXT-X-ENDLIST
        M3U8
    end

    it "resolves segment URLs against the base URL" do
      representation = video_representation
      representation.base_url = "https://cdn.example.com/media/"

      playlist = representation.to_m3u8.to_s
      playlist.should contain(%(#EXT-X-MAP:URI="https://cdn.example.com/media/init-stream0.m4s"))
      playlist.should contain("https://cdn.example.com/media/chunk-stream0-00001.m4s")
    end

    it "returns nil for non-audio/video representations" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="text"><Representation id="0"/></AdaptationSet>) +
        %(</Period></MPD>)
      )
      manifest.adaptation_sets.first.representations.first.to_m3u8.should be_nil
    end

    it "omits the VOD markers for dynamic manifests" do
      manifest = FFMPEG::DASH::Manifest.parse(<<-XML)
        <MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="dynamic">
          <Period>
            <AdaptationSet id="0" contentType="audio">
              <Representation id="0">
                <SegmentTemplate timescale="48000" media="chunk-$Number$.m4s">
                  <SegmentTimeline><S t="0" d="48000"/></SegmentTimeline>
                </SegmentTemplate>
              </Representation>
            </AdaptationSet>
          </Period>
        </MPD>
        XML

      playlist = manifest.adaptation_sets.first.representations.first.to_m3u8.to_s
      playlist.should_not contain("#EXT-X-PLAYLIST-TYPE:VOD")
      playlist.should_not contain("#EXT-X-ENDLIST")
      playlist.should contain("chunk-1.m4s")
    end
  end

  describe "#to_m3u8si" do
    it "builds an EXT-X-STREAM-INF entry" do
      video_representation.to_m3u8si.should eq(
        %(#EXT-X-STREAM-INF:BANDWIDTH=2500000,CODECS="avc1.640028",RESOLUTION=1920x1080\nstream0.m3u8)
      )
    end

    it "includes the audio and video group IDs" do
      video_representation.to_m3u8si(audio_group_id: "audio", video_group_id: "video").should eq(
        %(#EXT-X-STREAM-INF:BANDWIDTH=2500000,CODECS="avc1.640028",RESOLUTION=1920x1080,) +
        %(AUDIO="audio",VIDEO="video"\nstream0.m3u8)
      )
    end

    it "resolves the playlist URL against the base URL" do
      representation = video_representation
      representation.base_url = "https://cdn.example.com/media/"
      representation.to_m3u8si.to_s.should end_with("https://cdn.example.com/media/stream0.m3u8")
    end

    it "returns nil for non-audio/video representations" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="text"><Representation id="0"/></AdaptationSet>) +
        %(</Period></MPD>)
      )
      manifest.adaptation_sets.first.representations.first.to_m3u8si.should be_nil
    end
  end
end
