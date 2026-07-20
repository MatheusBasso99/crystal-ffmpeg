require "../spec_helper"

private def wav_copy_preset(filename : String? = nil) : FFMPEG::Preset
  FFMPEG::Preset.new(name: "wav copy", filename: filename) do |args|
    args.audio_codec_name("copy")
  end
end

describe FFMPEG::Transcoder do
  describe "#initialize" do
    it "records the configuration" do
      preset = wav_copy_preset
      transcoder = FFMPEG::Transcoder.new(
        name: "my pipeline",
        metadata: "opaque",
        presets: [preset] of FFMPEG::Preset,
        retries: -2,
        timeout: 90,
      )

      transcoder.name.should eq("my pipeline")
      transcoder.metadata.should eq("opaque")
      transcoder.presets.should eq([preset])
      transcoder.retries.should eq(2)
      transcoder.timeout.should eq(90.0)
      transcoder.checks.should eq([:exist?] of FFMPEG::Transcoder::Check)
      transcoder.reporters.should be_nil
    end
  end

  describe "#process" do
    it "runs every preset in a single ffmpeg command" do
      transcoder = FFMPEG::Transcoder.new(
        presets: [
          wav_copy_preset("%<basename>s.first.wav"),
          wav_copy_preset("%<basename>s.second.wav"),
        ] of FFMPEG::Preset
      )

      output_path = tmp_file(basename: "multi", ext: "wav")
      status = transcoder.process(fixture_media_file("hello.wav"), output_path)

      status.success?.should be_true
      status.paths.size.should eq(2)
      status.paths[0].should end_with(".first.wav")
      status.paths[1].should end_with(".second.wav")
      status.paths.each { |path| File.exists?(path).should be_true }
    end

    it "uses the output path itself for presets without a filename" do
      transcoder = FFMPEG::Transcoder.new(presets: [wav_copy_preset] of FFMPEG::Preset)
      output_path = tmp_file(basename: "plain", ext: "wav")

      status = transcoder.process(FFMPEG::Media.new(fixture_media_file("hello.wav")), output_path)

      status.paths.should eq([output_path])
      status.success?.should be_true
    end

    it "composes input arguments before the -i argument" do
      inargs_seen = false
      transcoder = FFMPEG::Transcoder.new(
        presets: [wav_copy_preset] of FFMPEG::Preset
      ) do |args|
        inargs_seen = true
        args.duration(1)
      end

      status = transcoder.process(fixture_media_file("hello.wav"), tmp_file(basename: "inargs", ext: "wav"))

      inargs_seen.should be_true
      status.success?.should be_true
    end

    it "yields reports from the configured reporters" do
      reports = [] of FFMPEG::Reporters::Output
      transcoder = FFMPEG::Transcoder.new(presets: [wav_copy_preset] of FFMPEG::Preset)

      transcoder.process(fixture_media_file("hello.wav"), tmp_file(basename: "reports", ext: "wav")) do |report|
        reports << report
      end

      reports.size.should be >= 1
    end

    it "retries failed runs with a retry context" do
      check_calls = 0
      retry_attempts = [] of Int32
      check = ->(_status : FFMPEG::Transcoder::Status) {
        check_calls += 1
        check_calls > 1
      }

      transcoder = FFMPEG::Transcoder.new(
        presets: [wav_copy_preset] of FFMPEG::Preset,
        checks: [check] of FFMPEG::Transcoder::Check,
        retries: 2
      ) do |args|
        args.context(:retry) { retry_attempts << 1 }
      end

      status = transcoder.process(fixture_media_file("hello.wav"), tmp_file(basename: "retry", ext: "wav"))

      status.success?.should be_true
      check_calls.should be >= 2
      retry_attempts.size.should be >= 1
    end

    it "returns the failed status when the retries are exhausted" do
      transcoder = FFMPEG::Transcoder.new(
        presets: [wav_copy_preset] of FFMPEG::Preset,
        checks: [->(_status : FFMPEG::Transcoder::Status) { false }] of FFMPEG::Transcoder::Check,
        retries: 1
      )

      status = transcoder.process(fixture_media_file("hello.wav"), tmp_file(basename: "exhausted", ext: "wav"))

      status.success?.should be_false
    end
  end

  describe "#process!" do
    it "raises when the transcode fails" do
      preset = FFMPEG::Preset.new(&.audio_codec_name("definitely_not_a_codec"))
      transcoder = FFMPEG::Transcoder.new(presets: [preset] of FFMPEG::Preset)

      expect_raises(FFMPEG::ExitError) do
        transcoder.process!(fixture_media_file("hello.wav"), tmp_file(basename: "bang", ext: "wav"))
      end
    end

    it "returns the status when the transcode succeeds" do
      transcoder = FFMPEG::Transcoder.new(presets: [wav_copy_preset] of FFMPEG::Preset)
      status = transcoder.process!(fixture_media_file("hello.wav"), tmp_file(basename: "bang-ok", ext: "wav"))
      status.success?.should be_true
    end
  end
end

describe FFMPEG::Transcoder::Status do
  describe "#success?" do
    it "requires a successful exit and all checks to pass" do
      path = tmp_file(basename: "status", ext: "txt")
      File.write(path, "content")

      status = FFMPEG::Transcoder::Status.new([path])
      status.success?.should be_false # no upstream status yet

      status.bind! { Process.new("/usr/bin/true").wait }
      status.success?.should be_true
    end

    it "fails when an output path does not exist" do
      status = FFMPEG::Transcoder::Status.new([tmp_file(basename: "missing", ext: "txt")])
      status.bind! { Process.new("/usr/bin/true").wait }
      status.success?.should be_false
    end

    it "supports proc checks" do
      path = tmp_file(basename: "proc-check", ext: "txt")
      File.write(path, "content")

      failing = FFMPEG::Transcoder::Status.new(
        [path],
        checks: [->(_status : FFMPEG::Transcoder::Status) { false }] of FFMPEG::Transcoder::Check
      )
      failing.bind! { Process.new("/usr/bin/true").wait }
      failing.success?.should be_false
    end

    it "raises on unknown symbol checks" do
      path = tmp_file(basename: "unknown-check", ext: "txt")
      File.write(path, "content")

      status = FFMPEG::Transcoder::Status.new([path], checks: [:nonsense] of FFMPEG::Transcoder::Check)
      status.bind! { Process.new("/usr/bin/true").wait }

      expect_raises(ArgumentError, /unknown check/i) do
        status.success?
      end
    end
  end

  describe "#exist?" do
    it "returns true only when every output path exists" do
      existing = tmp_file(basename: "exists", ext: "txt")
      File.write(existing, "content")

      FFMPEG::Transcoder::Status.new([existing]).exist?.should be_true
      FFMPEG::Transcoder::Status.new([existing, tmp_file(basename: "nope", ext: "txt")]).exist?.should be_false
    end
  end

  describe "#media" do
    it "returns media objects for the output paths" do
      status = FFMPEG::Transcoder::Status.new([fixture_media_file("hello.wav")])

      media = status.media
      media.size.should eq(1)
      media.first.loaded?.should be_true
      media.first.audio?.should be_true

      unloaded = status.media(load: false)
      unloaded.first.loaded?.should be_false
    end
  end
end
