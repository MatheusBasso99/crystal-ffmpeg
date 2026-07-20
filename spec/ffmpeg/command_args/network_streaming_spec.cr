require "../../spec_helper"

describe "FFMPEG::CommandArgs::NetworkStreaming" do
  it "adds reconnection defaults for remote media" do
    media = FFMPEG::Media.new("https://example.com/media.mp4", load: false)

    args = FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::NetworkStreaming
    end

    args.to_a.should eq([
      "-reconnect", "1",
      "-reconnect_streamed", "1",
      "-reconnect_on_network_error", "1",
      "-reconnect_on_http_error", "500,502,503,504",
      "-reconnect_delay_max", "30",
    ])
  end

  it "does nothing for local media" do
    media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)

    FFMPEG::CommandArgs.compose(media) do
      use FFMPEG::CommandArgs::NetworkStreaming
    end.to_a.should be_empty
  end
end
