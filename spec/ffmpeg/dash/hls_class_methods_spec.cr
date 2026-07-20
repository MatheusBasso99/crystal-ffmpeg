require "../../spec_helper"

private class HLSProbe
  include FFMPEG::DASH::HLSClassMethods

  def probe_quote(value) : String?
    quote(value)
  end

  def probe_tag(tag : String, attributes) : String
    m3u8t(tag, attributes)
  end
end

describe FFMPEG::DASH::HLSClassMethods do
  describe "#quote" do
    it "JSON-quotes values" do
      probe = HLSProbe.new
      probe.probe_quote("audio").should eq(%("audio"))
      probe.probe_quote(%(we"ird)).should eq(%("we\\"ird"))
      probe.probe_quote(128).should eq(%("128"))
    end

    it "returns nil for nil" do
      HLSProbe.new.probe_quote(nil).should be_nil
    end
  end

  describe "#m3u8t" do
    it "builds attribute-list tags, dropping nil values" do
      HLSProbe.new.probe_tag(
        "EXT-X-MEDIA",
        {"TYPE" => "AUDIO", "GROUP-ID" => %("audio"), "SKIPPED" => nil}
      ).should eq(%(#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio"))
    end

    it "builds value-list tags" do
      HLSProbe.new.probe_tag("EXTINF", [4.0, ""] of Float64 | String).should eq("#EXTINF:4.0,")
      HLSProbe.new.probe_tag("EXT-X-PLAYLIST-TYPE", ["VOD"]).should eq("#EXT-X-PLAYLIST-TYPE:VOD")
    end
  end
end
