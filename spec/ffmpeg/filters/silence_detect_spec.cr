require "../../spec_helper"

describe FFMPEG::Filters::SilenceDetect do
  it "formats without options" do
    filter = FFMPEG::Filters.silence_detect
    filter.type.audio?.should be_true
    filter.name.should eq("silencedetect")
    filter.to_s.should eq("silencedetect")
  end

  it "formats every option" do
    filter = FFMPEG::Filters.silence_detect(threshold: "-30dB", duration: 0.5, mono: true)
    filter.threshold.should eq("-30dB")
    filter.duration.should eq(0.5)
    filter.mono.should be_true
    filter.to_s.should eq("silencedetect=n=-30dB:d=0.5:m=true")
  end

  it "formats numeric thresholds" do
    FFMPEG::Filters.silence_detect(threshold: 0.001).to_s.should eq("silencedetect=n=0.001")
  end
end
