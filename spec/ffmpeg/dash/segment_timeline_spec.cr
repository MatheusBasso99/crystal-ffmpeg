require "../../spec_helper"

describe FFMPEG::DASH::SegmentTimeline do
  describe "#to_ranges" do
    it "expands the S elements with repeats into timescale ranges" do
      manifest = FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd"))
      timeline = manifest.adaptation_sets[0].representations[0]
        .segment_template.as(FFMPEG::DASH::SegmentTemplate)
        .segment_timeline.as(FFMPEG::DASH::SegmentTimeline)

      timeline.manifest.should be(manifest)
      timeline.to_ranges.should eq([
        0_i64..270_000_i64,
        270_000_i64..540_000_i64,
        810_000_i64..909_000_i64,
      ])
    end

    it "continues from the previous time without a t attribute" do
      manifest = FFMPEG::DASH::Manifest.parse(read_fixture_file("media", "dash.mpd"))
      timeline = manifest.adaptation_sets[1].representations[0]
        .segment_template.as(FFMPEG::DASH::SegmentTemplate)
        .segment_timeline.as(FFMPEG::DASH::SegmentTimeline)

      timeline.to_ranges.should eq([
        0_i64..143_500_i64,
        143_500_i64..287_500_i64,
        287_500_i64..431_500_i64,
        431_500_i64..484_800_i64,
      ])
    end
  end
end
