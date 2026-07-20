require "../../spec_helper"

describe FFMPEG::Filters::FPS do
  it "formats integer frame rates" do
    filter = FFMPEG::Filters.fps(30)
    filter.type.video?.should be_true
    filter.name.should eq("fps")
    filter.frame_rate.should eq(30)
    filter.to_s.should eq("fps=30")
  end

  it "formats float frame rates" do
    FFMPEG::Filters.fps(29.97).to_s.should eq("fps=29.97")
  end

  it "formats rational frame rates" do
    FFMPEG::Filters.fps(FFMPEG::Rational.new(30000, 1001)).to_s.should eq("fps=30000/1001")
  end
end
