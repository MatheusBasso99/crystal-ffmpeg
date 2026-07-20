require "../../spec_helper"

describe FFMPEG::Reporters::Output do
  it "matches and logs every line" do
    FFMPEG::Reporters::Output.match?("anything at all").should be_true
    FFMPEG::Reporters::Output.log?.should be_true
  end

  it "exposes the raw output line" do
    output = FFMPEG::Reporters::Output.new("Input #0, mov,mp4")
    output.output.should eq("Input #0, mov,mp4")
    output.to_s.should eq("Input #0, mov,mp4")
  end
end
