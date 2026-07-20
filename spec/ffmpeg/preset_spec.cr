require "../spec_helper"

private class UppercaseCommandArgs < FFMPEG::CommandArgs
  def arg(name : String, value = nil) : self
    super(name.upcase, value)
  end
end

describe FFMPEG::Preset do
  describe "#initialize" do
    it "records the name and metadata" do
      preset = FFMPEG::Preset.new(name: "My preset", metadata: {"quality" => "high"} of String => FFMPEG::Metadata)
      preset.name.should eq("My preset")
      preset.metadata.as(Hash)["quality"].should eq("high")
    end
  end

  describe "#filename" do
    it "renders the filename template" do
      preset = FFMPEG::Preset.new(filename: "%<basename>s.mp4")
      preset.filename(basename: "video", extname: ".mov").should eq("video.mp4")
    end

    it "returns nil without a template" do
      FFMPEG::Preset.new(name: "x").filename(basename: "video").should be_nil
    end
  end

  describe "#args" do
    it "composes the command arguments for the media" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      preset = FFMPEG::Preset.new do |args|
        args.audio_codec_name("aac")
        args.audio_bit_rate("128k")
      end

      preset.args(media).should eq(["-c:a", "aac", "-b:a", "128k"])
    end

    it "returns no arguments without a compose block" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)
      FFMPEG::Preset.new(name: "empty").args(media).should be_empty
    end

    it "passes the context through to the composition" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)
      preset = FFMPEG::Preset.new do |args|
        args.context(:retry) { raw_arg "-retried" }
      end

      preset.args(media).should be_empty
      preset.args(media, context: FFMPEG::RawCommandArgs::Context{:retry => true})
        .should eq(["-retried"])
    end

    it "uses the configured command args class" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false)
      preset = FFMPEG::Preset.new(command_args_klass: UppercaseCommandArgs) do |args|
        args.audio_codec_name("aac")
      end

      preset.args(media).should eq(["-C:A", "aac"])
    end
  end

  describe "#transcode" do
    it "transcodes the media through a single-preset transcoder" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      preset = FFMPEG::Preset.new(name: "wav copy", filename: "%<basename>s.copy.wav") do |args|
        args.audio_codec_name("copy")
      end
      output_path = tmp_file(basename: "preset-transcode", ext: "wav")

      status = preset.transcode(media, output_path)

      status.should be_a(FFMPEG::Transcoder::Status)
      status.success?.should be_true
      status.paths.size.should eq(1)
      status.paths.first.should end_with(".copy.wav")
      File.exists?(status.paths.first).should be_true
    end
  end

  describe "#transcode!" do
    it "raises when the transcode fails" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      preset = FFMPEG::Preset.new do |args|
        args.audio_codec_name("definitely_not_a_codec")
      end

      expect_raises(FFMPEG::ExitError) do
        preset.transcode!(media, tmp_file(basename: "preset-fail", ext: "wav"))
      end
    end

    it "returns the status when the transcode succeeds" do
      media = FFMPEG::Media.new(fixture_media_file("hello.wav"))
      preset = FFMPEG::Preset.new do |args|
        args.audio_codec_name("copy")
      end

      status = preset.transcode!(media, tmp_file(basename: "preset-ok", ext: "wav"))
      status.success?.should be_true
    end
  end
end
