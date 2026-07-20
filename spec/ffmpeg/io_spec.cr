require "../spec_helper"

private def write_script(content : String) : String
  path = tmp_file(basename: "script", ext: "sh")
  File.write(path, content)
  File.chmod(path, 0o755)
  path
end

describe FFMPEG::IO do
  describe ".timeout" do
    it "defaults to 30 seconds" do
      FFMPEG::IO.timeout.should eq(30.0)
    end

    it "can be reconfigured and disabled" do
      FFMPEG::IO.timeout = 5
      FFMPEG::IO.timeout.should eq(5.0)
      FFMPEG::IO.timeout = nil
      FFMPEG::IO.timeout.should be_nil
    ensure
      FFMPEG::IO.timeout = FFMPEG::IO::DEFAULT_TIMEOUT
    end
  end

  describe ".encoding" do
    it "defaults to UTF-8" do
      FFMPEG::IO.encoding.should eq("UTF-8")
    end
  end

  describe ".decode" do
    it "scrubs invalid UTF-8 byte sequences" do
      data = Bytes[0x68, 0x69, 0xE9, 0x21] # "hi<latin1 é>!"
      FFMPEG::IO.decode(data).should eq("hi�!")
    end

    it "decodes using a configured non-UTF-8 encoding" do
      FFMPEG::IO.encoding = "ISO-8859-1"
      data = Bytes[0x68, 0x69, 0xE9, 0x21]
      FFMPEG::IO.decode(data).should eq("hié!")
    ensure
      FFMPEG::IO.encoding = "UTF-8"
    end
  end

  describe ".encode" do
    it "scrubs a string of invalid byte sequences" do
      invalid = String.new(Bytes[0x61, 0xFF, 0x62])
      FFMPEG::IO.encode(invalid).should eq("a�b")
      FFMPEG::IO.encode("clean").should eq("clean")
    end
  end

  describe ".capture3" do
    it "captures stdout, stderr and the process status" do
      script = write_script("#!/bin/sh\necho out\necho err >&2\nexit 3\n")
      stdout, stderr, status = FFMPEG::IO.capture3(script)

      stdout.should eq("out\n")
      stderr.should eq("err\n")
      status.exit_code?.should eq(3)
    end

    it "captures large outputs from both streams without deadlocking" do
      script = write_script(<<-SH)
        #!/bin/sh
        i=0
        while [ $i -lt 4000 ]; do
          echo "stdout line $i"
          echo "stderr line $i" >&2
          i=$((i + 1))
        done
        SH
      stdout, stderr, status = FFMPEG::IO.capture3(script)

      stdout.lines.size.should eq(4000)
      stderr.lines.size.should eq(4000)
      status.success?.should be_true
    end

    it "works without a timeout" do
      stdout, _, status = FFMPEG::IO.capture3("/bin/echo", ["hello"], timeout: nil)
      stdout.should eq("hello\n")
      status.success?.should be_true
    end

    it "kills and reaps a child that produces no output within the wall-clock cap" do
      script = write_script("#!/bin/sh\nsleep 60\n")
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.3 seconds/) do
        FFMPEG::IO.capture3(script, timeout: 0.3)
      end

      (Time.instant - started).should be < 5.seconds
    end

    it "kills and reaps a child that streams output forever" do
      script = write_script("#!/bin/sh\nwhile :; do echo spam; done\n")
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within/) do
        FFMPEG::IO.capture3(script, timeout: 0.3)
      end

      (Time.instant - started).should be < 5.seconds
    end

    it "kills and reaps a child that closes its stdio but keeps running" do
      script = write_script("#!/bin/sh\nexec >/dev/null 2>&1\nsleep 60\n")
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within/) do
        FFMPEG::IO.capture3(script, timeout: 0.3)
      end

      (Time.instant - started).should be < 5.seconds
    end
  end

  describe ".popen3" do
    it "yields each chomped stderr line, splitting on \\r and \\n" do
      script = write_script("#!/bin/sh\nprintf 'one\\ntwo\\rthree\\n' >&2\necho stdout-data\n")
      lines = [] of String

      stdout, status = FFMPEG::IO.popen3(script) { |line| lines << line }

      lines.should eq(["one", "two", "three"])
      stdout.should eq("stdout-data\n")
      status.success?.should be_true
    end

    it "skips empty lines like the Ruby gem's IO#each" do
      script = write_script("#!/bin/sh\nprintf 'one\\n\\r\\n\\ntwo' >&2\n")
      lines = [] of String

      FFMPEG::IO.popen3(script) { |line| lines << line }

      lines.should eq(["one", "two"])
    end

    it "raises after the configured inactivity timeout and kills the child" do
      script = write_script("#!/bin/sh\necho banner >&2\nsleep 60\n")
      lines = [] of String
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /produced no output for 0\.3 seconds/) do
        FFMPEG::IO.popen3(script, inactivity: 0.3) { |line| lines << line }
      end

      lines.should eq(["banner"])
      (Time.instant - started).should be < 5.seconds
    end

    it "raises after the overall deadline even when output keeps flowing" do
      script = write_script("#!/bin/sh\nwhile :; do echo tick >&2; sleep 0.05; done\n")
      lines = [] of String
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.4 seconds/) do
        FFMPEG::IO.popen3(script, overall: 0.4, inactivity: 5.0) { |line| lines << line }
      end

      lines.size.should be >= 1
      (Time.instant - started).should be < 5.seconds
    end

    it "raises the overall deadline against a flooding child" do
      script = write_script("#!/bin/sh\nwhile :; do echo spam >&2; done\n")
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.3 seconds/) do
        FFMPEG::IO.popen3(script, overall: 0.3, inactivity: nil) { |_line| }
      end

      (Time.instant - started).should be < 5.seconds
    end

    it "raises the overall deadline against a silent child" do
      script = write_script("#!/bin/sh\nsleep 60\n")
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within 0\.3 seconds/) do
        FFMPEG::IO.popen3(script, overall: 0.3, inactivity: nil) { |_line| }
      end

      (Time.instant - started).should be < 5.seconds
    end

    it "runs without any timeout when both budgets are disabled" do
      script = write_script("#!/bin/sh\necho fin >&2\n")
      lines = [] of String

      _, status = FFMPEG::IO.popen3(script, overall: nil, inactivity: nil) { |line| lines << line }

      lines.should eq(["fin"])
      status.success?.should be_true
    end

    it "kills and reaps the child when the block raises" do
      script = write_script("#!/bin/sh\nwhile :; do echo spam >&2; done\n")
      started = Time.instant

      expect_raises(Exception, "boom") do
        FFMPEG::IO.popen3(script) { |_line| raise Exception.new("boom") }
      end

      (Time.instant - started).should be < 5.seconds
    end

    it "applies the overall deadline to a child that closes stderr but keeps stdout open" do
      script = write_script("#!/bin/sh\nexec 2>&-\nsleep 60\n")
      started = Time.instant

      expect_raises(FFMPEG::TimeoutError, /did not exit within/) do
        FFMPEG::IO.popen3(script, overall: 0.3) { |_line| }
      end

      (Time.instant - started).should be < 5.seconds
    end
  end
end
