require "../../spec_helper"

describe FFMPEG::Filters::SetSAR do
  it "formats string ratios" do
    filter = FFMPEG::Filters.set_sar("1/1")
    filter.type.video?.should be_true
    filter.sar.should eq("1/1")
    filter.to_s.should eq("setsar=1/1")
  end

  it "formats rational ratios" do
    FFMPEG::Filters.set_sar(FFMPEG::Rational.new(4, 3)).to_s.should eq("setsar=4/3")
  end

  it "formats numeric ratios" do
    FFMPEG::Filters.set_sar(1).to_s.should eq("setsar=1")
  end
end
