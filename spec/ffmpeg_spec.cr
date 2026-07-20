require "./spec_helper"

describe FFMPEG do
  describe ".logger" do
    it "defaults to the ffmpeg log source" do
      FFMPEG.logger.should be_a(Log)
      FFMPEG.logger.source.should eq("ffmpeg")
    end

    it "can be assigned and reset" do
      logger = Log.for("custom-ffmpeg")
      FFMPEG.logger = logger
      FFMPEG.logger.should be(logger)
    ensure
      FFMPEG.logger = nil
    end
  end

  describe ".reporters" do
    it "defaults to the Progress reporter" do
      FFMPEG.reporters.should eq([FFMPEG::Reporters::Progress])
    end

    it "can be assigned and reset" do
      FFMPEG.reporters = [FFMPEG::Reporters::Silence] of FFMPEG::Reporters::Output.class
      FFMPEG.reporters.should eq([FFMPEG::Reporters::Silence])
    ensure
      FFMPEG.reporters = nil
    end
  end

  describe ".threads" do
    it "defaults to nil and accepts integers" do
      FFMPEG.threads.should be_nil
      FFMPEG.threads = 2
      FFMPEG.threads.should eq(2)
    ensure
      FFMPEG.threads = nil
    end
  end

  describe ".timeout" do
    it "defaults to nil and accepts seconds" do
      FFMPEG.timeout.should be_nil
      FFMPEG.timeout = 90
      FFMPEG.timeout.should eq(90.0)
    ensure
      FFMPEG.timeout = nil
    end
  end

  describe ".io_timeout" do
    it "delegates to FFMPEG::IO.timeout" do
      FFMPEG.io_timeout.should eq(FFMPEG::IO.timeout)
      FFMPEG.io_timeout = 12
      FFMPEG::IO.timeout.should eq(12.0)
    ensure
      FFMPEG.io_timeout = FFMPEG::IO::DEFAULT_TIMEOUT
    end
  end

  describe ".io_encoding" do
    it "delegates to FFMPEG::IO.encoding" do
      FFMPEG.io_encoding.should eq("UTF-8")
      FFMPEG.io_encoding = "ISO-8859-1"
      FFMPEG::IO.encoding.should eq("ISO-8859-1")
    ensure
      FFMPEG.io_encoding = "UTF-8"
    end
  end

  describe ".ffmpeg_binary" do
    it "defaults to finding ffmpeg in the PATH" do
      FFMPEG.ffmpeg_binary.should contain("ffmpeg")
      File::Info.executable?(FFMPEG.ffmpeg_binary).should be_true
    end

    it "can be assigned an executable" do
      FFMPEG.ffmpeg_binary = MOCK_FFMPEG
      FFMPEG.ffmpeg_binary.should eq(MOCK_FFMPEG)
    ensure
      FFMPEG.ffmpeg_binary = nil
    end

    it "raises when the assigned value is not executable" do
      expect_raises(FFMPEG::Error, /is not executable/) do
        FFMPEG.ffmpeg_binary = "/path/to/nowhere/ffmpeg"
      end
    end
  end

  describe ".ffmpeg_version" do
    it "returns the version string from the ffmpeg binary" do
      with_fake_ffmpeg(stdout: "ffmpeg version 4.4.6 Copyright (c) 2000-2025 the FFmpeg developers\n") do
        FFMPEG.ffmpeg_version.should eq("4.4.6")
      end
    end

    it "handles versions with different formats" do
      with_fake_ffmpeg(stdout: "ffmpeg version 5.1.2-static https://johnvansickle.com/ffmpeg/\n") do
        FFMPEG.ffmpeg_version.should eq("5.1.2")
      end
    end

    it "caches the version until the binary changes" do
      with_fake_ffmpeg(stdout: "ffmpeg version 8.0 Copyright\n") do
        FFMPEG.ffmpeg_version.should eq("8.0")
        ENV["FAKE_FFPROBE_STDOUT"] = "ffmpeg version 9.9 Copyright\n"
        FFMPEG.ffmpeg_version.should eq("8.0")
      end
    end

    it "returns nil when the version cannot be parsed" do
      with_fake_ffmpeg(stdout: "gibberish\n") do
        FFMPEG.ffmpeg_version.should be_nil
      end
    end
  end

  describe ".ffmpeg_version?" do
    it "matches string prefixes and regexes" do
      with_fake_ffmpeg(stdout: "ffmpeg version 4.4.6 Copyright\n") do
        FFMPEG.ffmpeg_version?("4.4").should be_true
        FFMPEG.ffmpeg_version?(/^4\.\d+/).should be_true
        FFMPEG.ffmpeg_version?("5").should be_false
        FFMPEG.ffmpeg_version?(/^5/).should be_false
      end
    end

    it "returns false when the version is unknown" do
      with_fake_ffmpeg(stdout: "gibberish\n") do
        FFMPEG.ffmpeg_version?("4").should be_false
      end
    end
  end

  describe ".muxers" do
    it "returns the set of available muxer names and caches it" do
      muxers = FFMPEG.muxers
      muxers.should be_a(Set(String))
      muxers.should contain("mp4")
      muxers.should contain("matroska")
      muxers.should contain("webm")
      FFMPEG.muxers.should be(muxers)
    end
  end

  describe ".ffmpeg_capture3" do
    it "captures the output of an ffmpeg command" do
      stdout, _, status = FFMPEG.ffmpeg_capture3("-muxers", "-v", "quiet")
      stdout.should contain("mp4")
      status.success?.should be_true
    end
  end

  describe ".ffmpeg_popen3" do
    it "yields the stderr lines of an ffmpeg command" do
      lines = [] of String
      _, status = FFMPEG.ffmpeg_popen3(["-version"]) { |line| lines << line }
      status.success?.should be_true
    end
  end

  describe ".ffmpeg_execute" do
    it "returns the process status" do
      status = FFMPEG.ffmpeg_execute(["-i", fixture_media_file("hello.wav"), "-f", "null", "-"])

      status.should be_a(FFMPEG::Status)
      status.exitstatus.should eq(0)
      status.success?.should be_true
    end

    it "accepts splatted arguments" do
      status = FFMPEG.ffmpeg_execute("-i", fixture_media_file("hello.wav"), "-f", "null", "-")
      status.success?.should be_true
    end

    it "records non-reporter output lines on the status" do
      status = FFMPEG.ffmpeg_execute(["-i", fixture_media_file("hello.wav"), "-f", "null", "-"])
      status.output.to_s.should contain("Input #0")
    end

    context "when ffmpeg hangs" do
      it "raises after the IO (inactivity) timeout, killing the child" do
        with_mock_ffmpeg do
          with_io_timeout(0.5) do
            started = Time.instant

            expect_raises(FFMPEG::TimeoutError, /produced no output for 0\.5 seconds/) do
              FFMPEG.ffmpeg_execute!("hello", "world")
            end

            (Time.instant - started).should be < 10.seconds
          end
        end
      end

      it "raises after the overall timeout, killing the child" do
        with_mock_ffmpeg do
          started = Time.instant

          expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.5 seconds/) do
            FFMPEG.ffmpeg_execute(["-progress", "hello", "world"], timeout: 0.5)
          end

          (Time.instant - started).should be < 10.seconds
        end
      end

      it "honors the module-level overall timeout" do
        with_mock_ffmpeg do
          FFMPEG.timeout = 0.5

          expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.5 seconds/) do
            FFMPEG.ffmpeg_execute(["-progress", "hello", "world"])
          end
        ensure
          FFMPEG.timeout = nil
        end
      end
    end
  end

  describe ".ffmpeg_execute!" do
    it "raises an error when the process is unsuccessful" do
      expect_raises(FFMPEG::ExitError) do
        FFMPEG.ffmpeg_execute!("-v")
      end
    end

    it "returns the status when the process succeeds" do
      status = FFMPEG.ffmpeg_execute!(["-i", fixture_media_file("hello.wav"), "-f", "null", "-"])
      status.success?.should be_true
    end
  end

  describe ".ffprobe_binary" do
    it "defaults to finding ffprobe in the PATH" do
      FFMPEG.ffprobe_binary.should contain("ffprobe")
      File::Info.executable?(FFMPEG.ffprobe_binary).should be_true
    end

    it "can be assigned an executable" do
      FFMPEG.ffprobe_binary = FAKE_FFPROBE
      FFMPEG.ffprobe_binary.should eq(FAKE_FFPROBE)
    ensure
      FFMPEG.ffprobe_binary = nil
    end

    it "raises when the assigned value is not executable" do
      expect_raises(FFMPEG::Error, /is not executable/) do
        FFMPEG.ffprobe_binary = "/path/to/nowhere/ffprobe"
      end
    end
  end

  describe ".ffprobe_version" do
    it "returns the version string from the ffprobe binary" do
      with_fake_ffprobe(stdout: "ffprobe version 4.4.6 Copyright (c) 2007-2025 the FFmpeg developers\n") do
        FFMPEG.ffprobe_version.should eq("4.4.6")
      end
    end

    it "caches the version until the binary changes" do
      with_fake_ffprobe(stdout: "ffprobe version 8.0 Copyright\n") do
        FFMPEG.ffprobe_version.should eq("8.0")
        ENV["FAKE_FFPROBE_STDOUT"] = "ffprobe version 9.9 Copyright\n"
        FFMPEG.ffprobe_version.should eq("8.0")
      end
    end

    it "handles versions with different formats" do
      with_fake_ffprobe(stdout: "ffprobe version 5.1.2-static https://johnvansickle.com/ffmpeg/\n") do
        FFMPEG.ffprobe_version.should eq("5.1.2")
      end
    end
  end

  describe ".ffprobe_version?" do
    it "matches string prefixes and regexes" do
      with_fake_ffprobe(stdout: "ffprobe version 4.4.6 Copyright\n") do
        FFMPEG.ffprobe_version?("4.4").should be_true
        FFMPEG.ffprobe_version?(/^4\.\d+/).should be_true
        FFMPEG.ffprobe_version?("5").should be_false
        FFMPEG.ffprobe_version?(/^5/).should be_false
      end
    end
  end

  describe ".ffprobe_capture3" do
    it "captures the output of a ffprobe command" do
      stdout, _, status = FFMPEG.ffprobe_capture3("-version")
      stdout.should contain("ffprobe version")
      status.success?.should be_true
    end

    context "when ffprobe hangs on a corrupted input" do
      it "raises after the IO timeout, killing the child (the metadata-path fix)" do
        FFMPEG.ffprobe_binary = MOCK_FFMPEG

        with_io_timeout(0.5) do
          started = Time.instant

          expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.5 seconds/) do
            FFMPEG.ffprobe_capture3("-i", "corrupted.mp4")
          end

          (Time.instant - started).should be < 10.seconds
        end
      ensure
        FFMPEG.ffprobe_binary = nil
      end
    end
  end

  describe ".ffprobe_popen3" do
    it "yields the stderr lines of a ffprobe command" do
      lines = [] of String
      _, status = FFMPEG.ffprobe_popen3(["-version"]) { |line| lines << line }
      status.success?.should be_true
    end
  end

  describe ".exiftool_binary" do
    it "looks up exiftool in the PATH on first access" do
      binary = FFMPEG.exiftool_binary
      binary.nil?.should eq(Process.find_executable("exiftool").nil?)
    end

    it "can be assigned an executable and reset" do
      FFMPEG.exiftool_binary = FAKE_FFPROBE
      FFMPEG.exiftool_binary.should eq(FAKE_FFPROBE)
      FFMPEG.exiftool_binary = nil
      FFMPEG.exiftool_binary.should be_nil
    end

    it "raises when the assigned value is not executable" do
      expect_raises(FFMPEG::Error, /is not executable/) do
        FFMPEG.exiftool_binary = "/path/to/nowhere/exiftool"
      end
    end
  end

  describe ".exiftool_capture3" do
    it "captures the output of an exiftool command" do
      ENV["FAKE_FFPROBE_STDOUT"] = "exiftool output\n"
      FFMPEG.exiftool_binary = FAKE_FFPROBE

      stdout, _, status = FFMPEG.exiftool_capture3("-ver")
      stdout.should eq("exiftool output\n")
      status.success?.should be_true
    ensure
      ENV.delete("FAKE_FFPROBE_STDOUT")
      FFMPEG.exiftool_binary = nil
    end

    it "raises when no exiftool binary is available" do
      FFMPEG.exiftool_binary = nil

      expect_raises(FFMPEG::Error, /exiftool binary could not be found/) do
        FFMPEG.exiftool_capture3("-ver")
      end
    end
  end

  describe ".which" do
    it "finds an executable in the PATH" do
      File::Info.executable?(FFMPEG.which("sh")).should be_true
    end

    it "raises when the binary cannot be found" do
      expect_raises(FFMPEG::Error, /could not be found in the PATH/) do
        FFMPEG.which("definitely-not-a-real-binary-#{Random::Secure.hex(4)}")
      end
    end
  end
end
