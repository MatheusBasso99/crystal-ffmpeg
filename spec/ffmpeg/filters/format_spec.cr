require "../../spec_helper"

describe FFMPEG::Filters::Format do
  it "requires at least one option" do
    expect_raises(ArgumentError, /at least one/i) do
      FFMPEG::Filters.format
    end
  end

  it "formats single values" do
    filter = FFMPEG::Filters.format(pixel_formats: "yuv420p")
    filter.type.video?.should be_true
    filter.name.should eq("format")
    filter.pixel_formats.should eq("yuv420p")
    filter.to_s.should eq("format=pix_fmts=yuv420p")
  end

  it "formats array values as flags" do
    filter = FFMPEG::Filters.format(
      pixel_formats: ["yuv420p", "yuv422p"],
      color_spaces: ["bt709"],
      color_ranges: "tv"
    )
    filter.color_spaces.should eq(["bt709"])
    filter.color_ranges.should eq("tv")
    filter.to_s.should eq("format=pix_fmts=yuv420p|yuv422p:color_spaces=bt709:color_ranges=tv")
  end
end
