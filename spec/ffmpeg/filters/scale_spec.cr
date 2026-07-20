require "../../spec_helper"

describe FFMPEG::Filters::Scale do
  it "formats the target dimensions" do
    filter = FFMPEG::Filters.scale(width: -2, height: 1080)
    filter.type.video?.should be_true
    filter.name.should eq("scale")
    filter.width.should eq(-2)
    filter.height.should eq(1080)
    filter.to_s.should eq("scale=w=-2:h=1080")
  end

  it "formats every option" do
    filter = FFMPEG::Filters.scale(
      width: 1920,
      height: 1080,
      algorithm: "lanczos",
      in_color_space: "bt601",
      out_color_space: "bt709",
      in_color_range: "tv",
      out_color_range: "pc",
      in_color_primaries: "bt470bg",
      out_color_primaries: "bt709",
      in_color_transfer: "smpte170m",
      out_color_transfer: "bt709",
      in_chroma_location: "left",
      out_chroma_location: "center",
      force_original_aspect_ratio: "decrease",
      force_divisible_by: 2
    )
    filter.algorithm.should eq("lanczos")
    filter.in_color_space.should eq("bt601")
    filter.out_color_space.should eq("bt709")
    filter.in_color_range.should eq("tv")
    filter.out_color_range.should eq("pc")
    filter.in_color_primaries.should eq("bt470bg")
    filter.out_color_primaries.should eq("bt709")
    filter.in_color_transfer.should eq("smpte170m")
    filter.out_color_transfer.should eq("bt709")
    filter.in_chroma_location.should eq("left")
    filter.out_chroma_location.should eq("center")
    filter.force_original_aspect_ratio.should eq("decrease")
    filter.force_divisible_by.should eq(2)
    filter.to_s.should eq(
      "scale=w=1920:h=1080:flags=lanczos:in_color_matrix=bt601:out_color_matrix=bt709:" \
      "in_range=tv:out_range=pc:in_primaries=bt470bg:out_primaries=bt709:" \
      "in_transfer=smpte170m:out_transfer=bt709:in_chroma_loc=left:out_chroma_loc=center:" \
      "force_original_aspect_ratio=decrease:force_divisible_by=2"
    )
  end

  it "accepts string dimensions" do
    FFMPEG::Filters.scale(width: "iw/2", height: "ih/2").to_s.should eq("scale=w=iw/2:h=ih/2")
  end

  describe ".contained" do
    it "returns nil without bounds" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      FFMPEG::Filters::Scale.contained(media).should be_nil
    end

    it "scales landscape media by width when the ratio is wider than the bounds" do
      media = FFMPEG::Media.new(fixture_media_file("widescreen-multi-audio.mp4"))
      filter = FFMPEG::Filters::Scale.contained(media, max_width: 640, max_height: 480)
      filter.as(FFMPEG::Filters::Scale).to_s.should eq("scale=w=640:h=-2")
    end

    it "scales media by height when the ratio fits the bounds" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      filter = FFMPEG::Filters::Scale.contained(media, max_width: 640, max_height: 360)
      filter.as(FFMPEG::Filters::Scale).to_s.should eq("scale=w=-2:h=360")
    end

    it "swaps the bounds for rotated media" do
      media = FFMPEG::Media.new(fixture_media_file("rotated@90.mov"))
      filter = FFMPEG::Filters::Scale.contained(media, max_width: 360, max_height: 640)
      # The corrected ratio (9:16) fits the swapped bounds (640x360),
      # so the width is derived from the aspect ratio.
      filter.as(FFMPEG::Filters::Scale).to_s.should eq("scale=w=-2:h=360")
    end

    it "derives missing bounds from the aspect ratio" do
      media = FFMPEG::Media.new(fixture_media_file("landscape@4k60.mp4"))
      filter = FFMPEG::Filters::Scale.contained(media, max_width: 640)
      filter.as(FFMPEG::Filters::Scale).to_s.should eq("scale=w=640:h=-2")

      filter = FFMPEG::Filters::Scale.contained(media, max_height: 360)
      filter.as(FFMPEG::Filters::Scale).to_s.should eq("scale=w=-2:h=360")
    end
  end
end
