require "../../spec_helper"

describe FFMPEG::Filters::Grayscale do
  it "uses the format filter with the gray pixel format" do
    filter = FFMPEG::Filters.grayscale
    filter.should be_a(FFMPEG::Filters::Format)
    filter.type.video?.should be_true
    filter.to_s.should eq("format=pix_fmts=gray")
  end
end
