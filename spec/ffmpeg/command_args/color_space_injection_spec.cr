require "../../spec_helper"

private def media_with_color_space(codec : String, color_space : String?) : FFMPEG::Media
  stream = String.build do |json|
    json << %({"index": 0, "codec_type": "video", "codec_name": ) << codec.inspect
    json << %(, "color_space": ) << color_space.inspect if color_space
    json << '}'
  end
  media_with_metadata(ffprobe_json("mov,mp4,m4a,3gp,3g2,mj2", streams: "[#{stream}]"))
end

describe "FFMPEG::CommandArgs::ColorSpaceInjection" do
  it "injects bt709 metadata for H.264 with a reserved color space" do
    media = media_with_color_space("h264", "reserved")

    args = FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::ColorSpaceInjection
    end

    args.to_a.should eq([
      "-bsf:v", "h264_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1",
    ])
  end

  it "injects codec-specific metadata for HEVC" do
    media = media_with_color_space("hevc", "reserved")

    args = FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::ColorSpaceInjection
    end

    args.to_a.first(2).should eq([
      "-bsf:v", "hevc_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1",
    ])
  end

  it "does nothing for other codecs" do
    media = media_with_color_space("vp9", "reserved")

    FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::ColorSpaceInjection
    end.to_a.should be_empty
  end

  it "does nothing for known color spaces" do
    media = media_with_color_space("h264", "bt709")

    FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::ColorSpaceInjection
    end.to_a.should be_empty
  end

  it "does nothing without video streams" do
    media = media_with_metadata(ffprobe_json("wav"))

    FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::ColorSpaceInjection
    end.to_a.should be_empty
  end
end
