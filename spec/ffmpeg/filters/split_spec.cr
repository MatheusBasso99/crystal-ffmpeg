require "../../spec_helper"

describe FFMPEG::Filters::Split do
  it "formats without an output count" do
    filter = FFMPEG::Filters.split(nil)
    filter.type.video?.should be_true
    filter.output_count.should be_nil
    filter.to_s.should eq("split")
  end

  it "formats with an output count" do
    filter = FFMPEG::Filters.split(3)
    filter.output_count.should eq(3)
    filter.to_s.should eq("split=3")
  end

  it "supports output links for the split outputs" do
    FFMPEG::Filters.split(2).with_output_links("v0", "v1").to_s.should eq("split=2[v0][v1]")
  end
end
