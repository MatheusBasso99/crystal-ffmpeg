require "../../spec_helper"

private PROGRESS_LINE =
  "frame= 4126 fps=1592 q=-1.0 Lsize=   45465kB time=00:02:52.14 bitrate=2163.7kbits/s speed=66.4x"

describe FFMPEG::Reporters::Progress do
  describe ".log?" do
    it "returns false" do
      FFMPEG::Reporters::Progress.log?.should be_false
    end
  end

  describe ".match?" do
    it "matches progress lines" do
      FFMPEG::Reporters::Progress.match?(PROGRESS_LINE).should be_true
      FFMPEG::Reporters::Progress.match?("size=  1024kB time=00:00:01.00").should be_true
      FFMPEG::Reporters::Progress.match?("  time=00:00:01.00").should be_true
    end

    it "does not match other lines" do
      FFMPEG::Reporters::Progress.match?("Input #0, mov,mp4").should be_false
    end
  end

  describe "parsing" do
    it "parses the progress attributes" do
      progress = FFMPEG::Reporters::Progress.new(PROGRESS_LINE)

      progress.frame.should eq(4126)
      progress.fps.should eq(1592.0)
      progress.size.should eq("45465kB")
      progress.time.as(Float64).should be_close(172.14, 0.001)
      progress.bit_rate.should eq("2163.7kbits/s")
      progress.speed.should eq(66.4)
      progress.output.should eq(PROGRESS_LINE)
      progress.to_s.should eq(PROGRESS_LINE)
    end

    it "returns nil for missing attributes" do
      progress = FFMPEG::Reporters::Progress.new("size=N/A time=N/A")

      progress.frame.should be_nil
      progress.fps.should be_nil
      progress.time.should be_nil
      progress.speed.should be_nil
      progress.size.should eq("N/A")
    end
  end
end
