require "../../spec_helper"

private def segment_template : FFMPEG::DASH::SegmentTemplate
  FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd"))
    .adaptation_sets[0].representations[0].segment_template.as(FFMPEG::DASH::SegmentTemplate)
end

describe FFMPEG::DASH::SegmentTemplate do
  describe "attributes" do
    it "exposes the template attributes" do
      template = segment_template

      template.timescale.should eq(90_000)
      template.initialization.should eq("init-stream$RepresentationID$.m4s")
      template.media.should eq("chunk-stream$RepresentationID$-$Number%05d$.m4s")
      template.start_number.should eq(1)
      template.manifest.should be_a(FFMPEG::DASH::Manifest)
      template.representation.id.should eq(0)
    end
  end

  describe "#initialization_filename" do
    it "renders the representation ID" do
      segment_template.initialization_filename.should eq("init-stream0.m4s")
    end
  end

  describe "#media_filename" do
    it "renders the representation ID and the padded segment number" do
      template = segment_template
      template.media_filename(0).should eq("chunk-stream0-00001.m4s")
      template.media_filename(41).should eq("chunk-stream0-00042.m4s")
    end
  end

  describe "#segment_timeline" do
    it "returns the segment timeline" do
      segment_template.segment_timeline.should be_a(FFMPEG::DASH::SegmentTimeline)
    end
  end

  describe "#segment_query=" do
    it "appends the query to the initialization and media URLs" do
      template = segment_template
      template.segment_query = "token=abc"

      template.initialization.should eq("init-stream$RepresentationID$.m4s?token=abc")
      template.media.should eq("chunk-stream$RepresentationID$-$Number%05d$.m4s?token=abc")
    end

    it "ignores nil queries" do
      template = segment_template
      template.segment_query = nil
      template.initialization.should eq("init-stream$RepresentationID$.m4s")
    end
  end

  describe "#to_ranges" do
    it "converts the timeline to seconds" do
      segment_template.to_ranges.should eq([0.0..3.0, 3.0..6.0, 9.0..10.1])
    end

    it "returns nil without a segment timeline" do
      manifest = FFMPEG::DASH::Manifest.parse(
        %(<MPD xmlns="urn:mpeg:dash:schema:mpd:2011"><Period>) +
        %(<AdaptationSet id="0" contentType="audio"><Representation id="0">) +
        %(<SegmentTemplate timescale="48000" media="chunk-$Number$.m4s"/>) +
        %(</Representation></AdaptationSet></Period></MPD>)
      )
      template = manifest.adaptation_sets.first.representations.first.segment_template
      template.as(FFMPEG::DASH::SegmentTemplate).to_ranges.should be_nil
    end
  end
end
