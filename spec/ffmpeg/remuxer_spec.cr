require "../spec_helper"

# A check that fails a configurable number of times before passing,
# used to force the remuxer into its Annex B fallback on a healthy file.
private def failing_first_check(failures : Int32) : Array(FFMPEG::Transcoder::Check)
  calls = 0
  check = ->(_status : FFMPEG::Transcoder::Status) {
    calls += 1
    calls > failures
  }
  [check] of FFMPEG::Transcoder::Check
end

describe FFMPEG::Remuxer do
  describe ".annexb?" do
    it "returns true for H.264 and HEVC video media" do
      FFMPEG::Remuxer.annexb?(FFMPEG::Media.new(fixture_media_file("mkvh264.webm"))).should be_true
    end

    it "returns false for other codecs and audio-only media" do
      FFMPEG::Remuxer.annexb?(FFMPEG::Media.new(fixture_media_file("landscape@smol.webm"))).should be_false
      FFMPEG::Remuxer.annexb?(FFMPEG::Media.new(fixture_media_file("hello.wav"))).should be_false
    end
  end

  describe "#process" do
    it "remuxes via direct stream copy" do
      output_path = tmp_file(basename: "copy", ext: "mp4")

      status = FFMPEG::Remuxer.new.process(fixture_media_file("mkvh264.webm"), output_path)

      status.should be_a(FFMPEG::Transcoder::Status)
      status.success?.should be_true
      status.paths.should eq([output_path])
      File.size(output_path).should be > 0
    end

    it "returns the failed status for non-Annex-B media" do
      output_path = tmp_file(basename: "vp9", ext: "mp4")
      remuxer = FFMPEG::Remuxer.new(checks: failing_first_check(99))

      status = remuxer.process(fixture_media_file("landscape@smol.webm"), output_path)

      status.success?.should be_false
    end

    it "falls back to Annex B extraction when the direct copy fails" do
      output_path = tmp_file(basename: "annexb", ext: "mp4")
      # The first copy is failed artificially by the check; the fallback
      # (Annex B video + Matroska audio + re-mux) then runs for real.
      remuxer = FFMPEG::Remuxer.new(checks: failing_first_check(1))

      status = remuxer.process(fixture_media_file("mkvh264.webm"), output_path)

      status.success?.should be_true
      File.exists?(output_path).should be_true
      media = FFMPEG::Media.new(output_path)
      media.video_codec_name.should eq("h264")
      media.audio_streams?.should be_true
    end

    it "records a warning when the exiftool rotation restore fails" do
      output_path = tmp_file(basename: "warn", ext: "mp4")
      remuxer = FFMPEG::Remuxer.new(checks: failing_first_check(1))

      ENV["FAKE_FFPROBE_STDERR"] = "exiftool exploded"
      ENV["FAKE_FFPROBE_EXIT"] = "1"
      FFMPEG.exiftool_binary = FAKE_FFPROBE

      status = remuxer.process(fixture_media_file("mkvh264.webm"), output_path)

      status.success?.should be_true
      status.warnings?.should be_true
      status.warnings.first.should contain("ExifTool exited with non-zero status")
      status.warnings.first.should contain("exiftool exploded")
    ensure
      ENV.delete("FAKE_FFPROBE_STDERR")
      ENV.delete("FAKE_FFPROBE_EXIT")
      FFMPEG.exiftool_binary = nil
    end

    it "succeeds without warnings when exiftool succeeds" do
      output_path = tmp_file(basename: "exif-ok", ext: "mp4")
      remuxer = FFMPEG::Remuxer.new(checks: failing_first_check(1))

      FFMPEG.exiftool_binary = FAKE_FFPROBE

      status = remuxer.process(fixture_media_file("mkvh264.webm"), output_path)

      status.success?.should be_true
      status.warnings?.should be_false
    ensure
      FFMPEG.exiftool_binary = nil
    end

    it "returns the failed Annex B extraction status when it fails" do
      output_path = tmp_file(basename: "annexb-fail", ext: "mp4")
      # Fail the first copy AND every later run, so the annexb step fails too.
      remuxer = FFMPEG::Remuxer.new(checks: failing_first_check(99))

      status = remuxer.process(fixture_media_file("mkvh264.webm"), output_path)

      status.success?.should be_false
    end
  end

  describe "#process!" do
    it "raises when the remux fails" do
      with_fake_ffmpeg(stderr: "Error: kaboom\n", exit_code: 1) do
        expect_raises(FFMPEG::ExitError) do
          FFMPEG::Remuxer.new.process!(
            FFMPEG::Media.new(fixture_media_file("hello.wav"), load: false),
            tmp_file(basename: "bang", ext: "wav")
          )
        end
      end
    end

    it "returns the status when the remux succeeds" do
      status = FFMPEG::Remuxer.new.process!(
        fixture_media_file("hello.wav"),
        tmp_file(basename: "bang-ok", ext: "wav")
      )
      status.success?.should be_true
    end
  end
end
