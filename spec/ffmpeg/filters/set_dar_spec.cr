require "../../spec_helper"

describe FFMPEG::Filters::SetDAR do
  it "formats string ratios" do
    filter = FFMPEG::Filters.set_dar("16/9")
    filter.type.video?.should be_true
    filter.dar.should eq("16/9")
    filter.to_s.should eq("setdar=16/9")
  end

  it "formats rational ratios" do
    FFMPEG::Filters.set_dar(FFMPEG::Rational.new(16, 9)).to_s.should eq("setdar=16/9")
  end

  it "formats numeric ratios" do
    FFMPEG::Filters.set_dar(2).to_s.should eq("setdar=2")
  end
end
