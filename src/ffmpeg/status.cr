require "./errors"

module FFMPEG
  # The Status class represents the status of a ffmpeg process.
  # It wraps a `Process::Status` object (the `#upstream`) and records the
  # process output, its duration, and any non-fatal warnings.
  class Status
    # The captured output of the process.
    getter output = ::IO::Memory.new

    # The wall-clock duration of the bound run in seconds (see `#bind!`).
    getter duration : Float64?

    # The underlying `Process::Status` (set by `#bind!`).
    getter upstream : Process::Status?

    @mutex = Mutex.new
    @warnings = [] of String

    # Raises an error if the subprocess did not finish successfully,
    # sniffing an error line out of the captured output for the message.
    #
    # Raises `FFMPEG::ExitError` if the subprocess exited with a non-zero exit code.
    def assert! : self
      return self if success?

      message = output.to_s[/(?mi)\b(?:error|invalid|failed|could not)\b.+$/]?
      message ||= "FFmpeg exited with non-zero exit status"

      raise ExitError.new("#{message} (code: #{exitstatus})", output)
    end

    # Binds the status to an upstream `Process::Status`, timing the run.
    #
    # The block is expected to return the `Process::Status` of the process
    # whose output was recorded on `#output`.
    def bind!(& : -> Process::Status) : self
      @mutex.synchronize do
        started_at = Time.instant
        @upstream = yield
        @duration = (Time.instant - started_at).total_seconds
      end
      self
    end

    # Returns `true` if the subprocess exited successfully.
    # Returns `false` when no upstream status has been bound yet.
    def success? : Bool
      @upstream.try(&.success?) || false
    end

    # Returns the exit code of the subprocess, or `nil` if the status has not
    # been bound or the process was terminated by a signal.
    def exitstatus : Int32?
      @upstream.try(&.exit_code?)
    end

    # Returns a copy of all warnings associated with this status.
    # Warnings are non-fatal messages added during processing, e.g. when an
    # optional post-processing step fails.
    def warnings : Array(String)
      @mutex.synchronize { @warnings.dup }
    end

    # Returns `true` if any warnings have been added to this status.
    def warnings? : Bool
      @mutex.synchronize { !@warnings.empty? }
    end

    # Appends a warning message to this status.
    # Warnings are non-fatal and do not affect `#success?`.
    def warn!(message : String) : Nil
      @mutex.synchronize { @warnings << message }
    end
  end
end
