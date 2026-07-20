require "../../spec_helper"

describe FFMPEG::Reporters::Silence do
  describe ".log?" do
    it "returns false" do
      FFMPEG::Reporters::Silence.log?.should be_false
    end
  end

  describe ".match?" do
    it "matches silencedetect lines" do
      FFMPEG::Reporters::Silence.match?("[silencedetect @ 0x600002964b00] silence_start: 4.68537").should be_true
    end

    it "does not match other lines" do
      FFMPEG::Reporters::Silence.match?("frame= 4126 fps=1592").should be_false
    end
  end

  describe "parsing" do
    it "parses a silence start line" do
      silence = FFMPEG::Reporters::Silence.new("[silencedetect @ 0x600002964b00] silence_start: 4.68537")

      silence.filter_id.should eq("0x600002964b00")
      silence.start.should eq(4.68537)
      silence.end_time.should be_nil
      silence.duration.should be_nil
    end

    it "parses a silence end line" do
      silence = FFMPEG::Reporters::Silence.new(
        "[silencedetect @ 0x600002964b00] silence_end: 5.972765 | silence_duration: 1.287396"
      )

      silence.filter_id.should eq("0x600002964b00")
      silence.start.should be_nil
      silence.end_time.should eq(5.972765)
      silence.duration.should eq(1.287396)
    end
  end
end
