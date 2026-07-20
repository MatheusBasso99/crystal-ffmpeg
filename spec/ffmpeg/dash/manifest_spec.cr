require "../../spec_helper"

private def parsed_manifest : FFMPEG::DASH::Manifest
  FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd"))
end

describe FFMPEG::DASH::Manifest do
  describe ".parse" do
    it "parses a MPD document" do
      manifest = parsed_manifest
      manifest.document.should be_a(XML::Document)
      manifest.xmlns.should eq({"xmlns" => "urn:mpeg:dash:schema:mpd:2011"})
    end
  end

  describe "#type" do
    it "returns the MPD type" do
      parsed_manifest.type.should eq("static")
    end

    it "returns nil for documents without a MPD root" do
      FFMPEG::DASH::Manifest.parse("<Other/>").type.should be_nil
    end
  end

  describe "#vod?" do
    it "returns true unless the MPD is dynamic" do
      parsed_manifest.vod?.should be_true

      dynamic = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="dynamic"><Period/></MPD>)
      )
      dynamic.vod?.should be_false
    end
  end

  describe "#adaptation_sets" do
    it "returns the adaptation sets of the first period" do
      sets = parsed_manifest.adaptation_sets
      sets.size.should eq(2)
      sets[0].content_type.should eq("video")
      sets[1].content_type.should eq("audio")
    end

    it "returns an empty array for documents without a MPD root" do
      FFMPEG::DASH::Manifest.parse("<Other/>").adaptation_sets.should be_empty
    end
  end

  describe "#base_url=" do
    it "sets the base URL on every representation" do
      manifest = parsed_manifest
      manifest.base_url = "https://cdn.example.com/media/"

      xml = manifest.to_xml
      xml.scan(/<BaseURL>https:\/\/cdn\.example\.com\/media\/<\/BaseURL>/).size.should eq(3)

      manifest.adaptation_sets.each do |set|
        set.representations.each do |representation|
          representation.base_url.should eq("https://cdn.example.com/media/")
        end
      end
    end
  end

  describe "#segment_query=" do
    it "appends the query to every segment template URL" do
      manifest = parsed_manifest
      manifest.segment_query = "token=abc"

      xml = manifest.to_xml
      xml.should contain("init-stream$RepresentationID$.m4s?token=abc")
      xml.should contain("chunk-stream$RepresentationID$-$Number%05d$.m4s?token=abc")
    end
  end

  describe "#to_xml" do
    it "serializes the document" do
      xml = parsed_manifest.to_xml
      xml.should contain(%(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"))
      xml.should contain("<AdaptationSet")
      xml.should contain("<SegmentTimeline>")
    end

    it "round-trips through another parse" do
      reparsed = FFMPEG::DASH::Manifest.parse(parsed_manifest.to_xml)
      reparsed.adaptation_sets.size.should eq(2)
    end
  end

  describe "#to_m3u8" do
    it "builds a HLS master playlist" do
      manifest = parsed_manifest
      manifest.base_url = "https://cdn.example.com/media/"

      manifest.to_m3u8.should eq(<<-M3U8)
        #EXTM3U
        #EXT-X-VERSION:6
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="und",LANGUAGE="und",DEFAULT=YES,AUTOSELECT=YES,URI="https://cdn.example.com/media/stream2.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=2500000,CODECS="avc1.640028",RESOLUTION=1920x1080,AUDIO="audio"
        https://cdn.example.com/media/stream0.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=1250000,CODECS="avc1.640028",RESOLUTION=1280x720,AUDIO="audio"
        https://cdn.example.com/media/stream1.m3u8
        M3U8
    end

    it "omits the audio group with a single adaptation set type" do
      manifest = FFMPEG::DASH::Manifest.parse(<<-XML)
        <MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static">
          <Period>
            <AdaptationSet id="0" contentType="audio">
              <Representation id="0" codecs="mp4a.40.2" bandwidth="128000">
                <SegmentTemplate timescale="48000" media="chunk-$Number$.m4s"/>
              </Representation>
            </AdaptationSet>
          </Period>
        </MPD>
        XML

      manifest.to_m3u8.should eq(<<-M3U8)
        #EXTM3U
        #EXT-X-VERSION:6
        #EXT-X-STREAM-INF:BANDWIDTH=128000,CODECS="mp4a.40.2"
        stream0.m3u8
        M3U8
    end

    it "ignores non-audio/video adaptation sets" do
      manifest = FFMPEG::DASH::Manifest.parse(<<-XML)
        <MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static">
          <Period>
            <AdaptationSet id="0" contentType="text">
              <Representation id="0" bandwidth="1000"/>
            </AdaptationSet>
          </Period>
        </MPD>
        XML

      manifest.to_m3u8.should eq("#EXTM3U\n#EXT-X-VERSION:6")
    end
  end
end
