module FFMPEG
  # A duration in seconds accepted by the timeout-related APIs.
  alias Seconds = Int32 | Int64 | Float64

  # Base class for all errors raised by the FFMPEG module.
  class Error < Exception
  end

  # Raised by `FFMPEG::Status#assert!` if the underlying
  # process status has a non-zero exit code.
  class ExitError < Error
    # The captured output of the process that exited with a non-zero status.
    getter output : ::IO::Memory

    def initialize(message : String, @output : ::IO::Memory)
      super(message)
    end
  end

  # Raised when a supervised subprocess exceeds its time budget.
  #
  # Two distinct budgets exist (see `FFMPEG::IO`):
  # * a total wall-clock cap for capture-style calls (`FFMPEG::IO.capture3`),
  #   protecting against subprocesses that hang without producing output
  #   (e.g. `ffprobe` reading a corrupted file), and
  # * an inactivity timeout plus an optional overall cap for streaming calls
  #   (`FFMPEG::IO.popen3` / `FFMPEG.ffmpeg_execute`).
  #
  # In both cases the child process is killed and reaped before this error
  # is raised, so no zombie processes or stuck worker slots are left behind.
  class TimeoutError < Error
  end
end
