require "../spec_helper"

private def successful_status : Process::Status
  Process.new("/usr/bin/true").wait
end

private def failed_status : Process::Status
  Process.new("/usr/bin/false").wait
end

describe FFMPEG::Status do
  describe "#bind!" do
    it "binds the upstream process status and times the run" do
      status = FFMPEG::Status.new
      status.upstream.should be_nil
      status.duration.should be_nil

      status.bind! { successful_status }.should be(status)

      status.upstream.should_not be_nil
      status.duration.as(Float64).should be >= 0.0
    end
  end

  describe "#success?" do
    it "returns false without an upstream status" do
      FFMPEG::Status.new.success?.should be_false
    end

    it "delegates to the upstream status" do
      FFMPEG::Status.new.bind! { successful_status }.success?.should be_true
      FFMPEG::Status.new.bind! { failed_status }.success?.should be_false
    end
  end

  describe "#exitstatus" do
    it "returns nil without an upstream status" do
      FFMPEG::Status.new.exitstatus.should be_nil
    end

    it "returns the upstream exit code" do
      FFMPEG::Status.new.bind! { successful_status }.exitstatus.should eq(0)
      FFMPEG::Status.new.bind! { failed_status }.exitstatus.should eq(1)
    end
  end

  describe "#assert!" do
    it "returns self on success" do
      status = FFMPEG::Status.new.bind! { successful_status }
      status.assert!.should be(status)
    end

    it "raises an ExitError on failure with a default message" do
      status = FFMPEG::Status.new.bind! { failed_status }

      error = expect_raises(FFMPEG::ExitError, /non-zero exit status \(code: 1\)/) do
        status.assert!
      end
      error.output.should be(status.output)
    end

    it "sniffs an error line out of the output" do
      status = FFMPEG::Status.new
      status.output << "some progress\n"
      status.output << "Error while decoding stream #0:0\n"
      status.bind! { failed_status }

      expect_raises(FFMPEG::ExitError, /Error while decoding stream #0:0 \(code: 1\)/) do
        status.assert!
      end
    end

    it "matches error keywords case-insensitively" do
      status = FFMPEG::Status.new
      status.output << "Something invalid happened here\n"
      status.bind! { failed_status }

      expect_raises(FFMPEG::ExitError, /invalid happened here/) do
        status.assert!
      end
    end
  end

  describe "#warnings" do
    it "records non-fatal warnings" do
      status = FFMPEG::Status.new
      status.warnings?.should be_false
      status.warnings.should be_empty

      status.warn!("something minor went wrong")

      status.warnings?.should be_true
      status.warnings.should eq(["something minor went wrong"])
    end

    it "returns a defensive copy" do
      status = FFMPEG::Status.new
      status.warn!("one")
      status.warnings << "two"
      status.warnings.should eq(["one"])
    end
  end
end
