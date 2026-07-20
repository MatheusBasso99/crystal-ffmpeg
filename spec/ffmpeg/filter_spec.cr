require "../spec_helper"

describe FFMPEG::Filter do
  describe ".join" do
    it "joins filters into a chain, dropping nils" do
      scale = FFMPEG::Filter.new(:video, "scale", w: -2, h: 720)
      fps = FFMPEG::Filter.new(:video, "fps")

      FFMPEG::Filter.join(scale, nil, fps).should eq("scale=w=-2:h=720,fps")
      FFMPEG::Filter.join([scale, nil, fps] of FFMPEG::Filter?).should eq("scale=w=-2:h=720,fps")
    end
  end

  describe "#initialize" do
    it "records the type, name and options" do
      filter = FFMPEG::Filter.new(:video, "scale", w: -2, h: 720)
      filter.type.video?.should be_true
      filter.name.should eq("scale")
      filter.kwargs.should eq({"w" => -2, "h" => 720} of String => FFMPEG::Filter::KwargValue)
    end

    it "drops nil options and stores no options when all are nil" do
      FFMPEG::Filter.new(:video, "scale", w: nil).kwargs.should be_nil
      FFMPEG::Filter.new(:audio, "silencedetect").kwargs.should be_nil
    end
  end

  describe "#to_s" do
    it "formats the filter without options" do
      FFMPEG::Filter.new(:audio, "silencedetect").to_s.should eq("silencedetect")
    end

    it "formats the filter with options" do
      FFMPEG::Filter.new(:video, "scale", w: -2, h: 720).to_s.should eq("scale=w=-2:h=720")
    end

    it "formats array options as flags" do
      filter = FFMPEG::Filter.new(:video, "scale", flags: ["lanczos"] of FFMPEG::Filter::FlagValue)
      filter.to_s.should eq("scale=flags=lanczos")
    end

    it "includes input and output links" do
      filter = FFMPEG::Filter.new(:video, "scale", w: -2, h: 720)
      filter.with_input_link("0:v").with_output_link("v0").to_s.should eq("[0:v]scale=w=-2:h=720[v0]")
    end
  end

  describe "#with_input_link / #with_input_links" do
    it "clones the filter with the input links" do
      filter = FFMPEG::Filter.new(:audio, "silencedetect")

      linked = filter.with_input_link("0:a:0")
      linked.to_s.should eq("[0:a:0]silencedetect")
      filter.to_s.should eq("silencedetect")

      linked.with_input_link("0:a:1").input_links.should eq(["0:a:0", "0:a:1"])
      linked.with_input_links("1:a").input_links.should eq(["1:a"])
    end

    it "mutates in place with the bang variants" do
      filter = FFMPEG::Filter.new(:audio, "silencedetect")
      filter.with_input_link!("0:a:0")
      filter.to_s.should eq("[0:a:0]silencedetect")
      filter.with_input_links!("1:a", "2:a")
      filter.input_links.should eq(["1:a", "2:a"])
    end
  end

  describe "#with_output_link / #with_output_links" do
    it "clones the filter with the output links" do
      filter = FFMPEG::Filter.new(:audio, "silencedetect")

      linked = filter.with_output_link("a0")
      linked.to_s.should eq("silencedetect[a0]")
      filter.to_s.should eq("silencedetect")

      linked.with_output_links("a0", "a1").output_links.should eq(["a0", "a1"])
    end

    it "mutates in place with the bang variants" do
      filter = FFMPEG::Filter.new(:audio, "silencedetect")
      filter.with_output_link!("a0")
      filter.with_output_links!("b0", "b1")
      filter.to_s.should eq("silencedetect[b0][b1]")
    end
  end

  describe FFMPEG::Filter::Type do
    it "exposes the single-letter stream prefix" do
      FFMPEG::Filter::Type::Video.prefix.should eq("v")
      FFMPEG::Filter::Type::Audio.prefix.should eq("a")
    end
  end
end
