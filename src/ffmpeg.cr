require "log"
require "set"

require "./ffmpeg/errors"
require "./ffmpeg/io"
require "./ffmpeg/status"
require "./ffmpeg/reporters/output"
require "./ffmpeg/reporters/progress"
require "./ffmpeg/reporters/silence"

# The FFMPEG module allows you to customise the behaviour of the FFMPEG library,
# and provides a set of methods to directly interact with the ffmpeg and ffprobe binaries.
#
# ```
# FFMPEG.logger = Log.for("my-ffmpeg")
# FFMPEG.io_timeout = 60
# FFMPEG.ffmpeg_binary = "/usr/local/bin/ffmpeg"
# FFMPEG.ffprobe_binary = "/usr/local/bin/ffprobe"
# ```
#
# NOTE: `FFMPEG.threads` configures ffmpeg's own `-threads` CLI argument
# (codec worker threads *inside* the ffmpeg process). It has nothing to do
# with Crystal execution contexts or OS threads in the host program.
module FFMPEG
  @@mutex = Mutex.new(:reentrant)
  @@logger : ::Log?
  @@reporters : Array(Reporters::Output.class)?
  @@threads : Int32?
  @@timeout : Float64?
  @@ffmpeg_binary : String?
  @@ffmpeg_version : String?
  @@muxers : Set(String)?
  @@ffprobe_binary : String?
  @@ffprobe_version : String?
  @@exiftool_binary : String?
  @@exiftool_checked = false

  # Returns the FFMPEG logger. Defaults to `Log.for("ffmpeg")`.
  def self.logger : ::Log
    @@mutex.synchronize { @@logger ||= ::Log.for("ffmpeg") }
  end

  # Sets the FFMPEG logger (`nil` restores the default).
  def self.logger=(logger : ::Log?) : ::Log?
    @@mutex.synchronize { @@logger = logger }
  end

  # Returns the reporter classes used by default to parse the output of the
  # ffmpeg command. Defaults to `[FFMPEG::Reporters::Progress]`.
  def self.reporters : Array(Reporters::Output.class)
    @@mutex.synchronize { @@reporters ||= [Reporters::Progress] of Reporters::Output.class }
  end

  # Sets the default reporter classes (`nil` restores the default).
  def self.reporters=(reporters : Array(Reporters::Output.class)?) : Array(Reporters::Output.class)?
    @@mutex.synchronize { @@reporters = reporters }
  end

  # Returns the number of threads ffmpeg is asked to use via its `-threads`
  # CLI argument (used by the shipped presets). Defaults to `nil` (unset).
  #
  # NOTE: This configures the ffmpeg *subprocess*, not Crystal parallelism.
  def self.threads : Int32?
    @@threads
  end

  # Sets the number of ffmpeg codec worker threads (see `.threads`).
  def self.threads=(threads : Int32 | Int64?) : Int32?
    @@threads = threads.try(&.to_i32)
  end

  # Returns the overall wall-clock cap in seconds applied to
  # `.ffmpeg_execute` runs. Defaults to `nil` (no overall cap; the
  # `.io_timeout` inactivity timeout still applies).
  def self.timeout : Float64?
    @@timeout
  end

  # Sets the overall wall-clock cap in seconds for `.ffmpeg_execute` runs.
  def self.timeout=(timeout : Seconds?) : Float64?
    @@timeout = timeout.try(&.to_f64)
  end

  # Returns the timeout in seconds that's used when waiting for ffmpeg
  # output, and as the total wall-clock cap for metadata (`capture3`) calls.
  # Defaults to 30 seconds.
  def self.io_timeout : Float64?
    FFMPEG::IO.timeout
  end

  # Sets the I/O timeout in seconds (`nil` disables it).
  def self.io_timeout=(timeout : Seconds?) : Float64?
    FFMPEG::IO.timeout = timeout
  end

  # Returns the encoding used when reading ffmpeg output. Defaults to UTF-8.
  def self.io_encoding : String
    FFMPEG::IO.encoding
  end

  # Sets the encoding used when reading ffmpeg output.
  def self.io_encoding=(encoding : String) : String
    FFMPEG::IO.encoding = encoding
  end

  # Sets the path to the ffmpeg binary (`nil` resets it to PATH lookup).
  #
  # Raises `FFMPEG::Error` if the given path is not an executable.
  def self.ffmpeg_binary=(path : String | Path?) : String?
    if !path.nil? && !File::Info.executable?(path.to_s)
      raise Error.new("The ffmpeg binary, '#{path}', is not executable")
    end

    @@mutex.synchronize do
      @@ffmpeg_version = nil
      @@muxers = nil
      @@ffmpeg_binary = path.try(&.to_s)
    end
  end

  # Returns the path to the ffmpeg binary.
  # Defaults to the first ffmpeg binary found in the PATH.
  #
  # Raises `FFMPEG::Error` if no ffmpeg binary can be found.
  def self.ffmpeg_binary : String
    @@mutex.synchronize { @@ffmpeg_binary ||= which("ffmpeg") }
  end

  # Returns the version of the ffmpeg binary (e.g. `"4.4.6"`, `"8.0"`),
  # or `nil` if the version cannot be determined.
  def self.ffmpeg_version : String?
    @@mutex.synchronize do
      @@ffmpeg_version ||= begin
        stdout, _, _ = FFMPEG::IO.capture3(ffmpeg_binary, ["-version"])
        stdout[/ffmpeg version (\d+\.\d+(?:\.\d+)?)/i, 1]?
      end
    end
  end

  # Returns `true` if the ffmpeg version matches the given pattern.
  # A `String` pattern matches as a version prefix, a `Regex` via `=~`.
  def self.ffmpeg_version?(pattern : String | Regex) : Bool
    version_matches?(ffmpeg_version, pattern)
  end

  # Returns the set of available muxer names for the ffmpeg binary.
  def self.muxers : Set(String)
    @@mutex.synchronize do
      @@muxers ||= begin
        stdout, _, _ = ffmpeg_capture3("-muxers", "-v", "quiet")
        stdout.scan(/(?m)^\s*E\S*\s+(\S+)/).map(&.[1]).to_set
      end
    end
  end

  # Safely captures the standard output and the standard error of the ffmpeg
  # command (with `-y` prepended), bounded by the `.io_timeout` wall-clock cap.
  def self.ffmpeg_capture3(args : Enumerable(String)) : {String, String, Process::Status}
    command = ffmpeg_binary
    full_args = ["-y"].concat(args.to_a)
    logger.debug { "ffmpeg #{Process.quote(full_args)}" }
    FFMPEG::IO.capture3(command, full_args)
  end

  # :ditto:
  def self.ffmpeg_capture3(*args : String) : {String, String, Process::Status}
    ffmpeg_capture3(args.to_a)
  end

  # Starts a new ffmpeg process (with `-y` prepended), yielding each line of
  # its standard error under inactivity supervision, and returns the captured
  # standard output and the process status (see `FFMPEG::IO.popen3`).
  def self.ffmpeg_popen3(
    args : Enumerable(String) = [] of String,
    overall : Float64? = nil,
    inactivity : Float64? = FFMPEG::IO.timeout,
    & : String ->
  ) : {String, Process::Status}
    command = ffmpeg_binary
    full_args = ["-y"].concat(args.to_a)
    logger.debug { "ffmpeg #{Process.quote(full_args)}" }
    FFMPEG::IO.popen3(command, full_args, overall: overall, inactivity: inactivity) do |line|
      yield line
    end
  end

  # Executes a ffmpeg command (with `-y` prepended).
  #
  # Each line of ffmpeg's standard error is matched against the *reporters*
  # (defaults to `.reporters`); matching lines are yielded to the block as
  # reporter instances, and loggable lines are recorded on the status output.
  #
  # The run is bounded by the `.io_timeout` inactivity timeout and the
  # *timeout* (defaults to `.timeout`) overall wall-clock cap.
  def self.ffmpeg_execute(
    args : Enumerable(String),
    status : Status? = nil,
    reporters : Array(Reporters::Output.class)? = nil,
    timeout : Seconds? = nil,
    &block : Reporters::Output ->
  ) : Status
    command = ffmpeg_binary
    full_args = ["-y"].concat(args.to_a)
    logger.debug { "ffmpeg #{Process.quote(full_args)}" }
    execute(command, full_args, status, reporters, timeout.try(&.to_f64), &block)
  end

  # :ditto:
  def self.ffmpeg_execute(
    args : Enumerable(String),
    status : Status? = nil,
    reporters : Array(Reporters::Output.class)? = nil,
    timeout : Seconds? = nil,
  ) : Status
    ffmpeg_execute(args, status, reporters, timeout) { |_report| }
  end

  # :ditto:
  def self.ffmpeg_execute(*args : String) : Status
    ffmpeg_execute(args.to_a)
  end

  # Executes a ffmpeg command and raises `FFMPEG::ExitError`
  # if the subprocess did not finish successfully.
  def self.ffmpeg_execute!(
    args : Enumerable(String),
    status : Status? = nil,
    reporters : Array(Reporters::Output.class)? = nil,
    timeout : Seconds? = nil,
    &block : Reporters::Output ->
  ) : Status
    ffmpeg_execute(args, status, reporters, timeout, &block).assert!
  end

  # :ditto:
  def self.ffmpeg_execute!(
    args : Enumerable(String),
    status : Status? = nil,
    reporters : Array(Reporters::Output.class)? = nil,
    timeout : Seconds? = nil,
  ) : Status
    ffmpeg_execute(args, status, reporters, timeout).assert!
  end

  # :ditto:
  def self.ffmpeg_execute!(*args : String) : Status
    ffmpeg_execute!(args.to_a)
  end

  # Sets the path to the ffprobe binary (`nil` resets it to PATH lookup).
  #
  # Raises `FFMPEG::Error` if the given path is not an executable.
  def self.ffprobe_binary=(path : String | Path?) : String?
    if !path.nil? && !File::Info.executable?(path.to_s)
      raise Error.new("The ffprobe binary, '#{path}', is not executable")
    end

    @@mutex.synchronize do
      @@ffprobe_version = nil
      @@ffprobe_binary = path.try(&.to_s)
    end
  end

  # Returns the path to the ffprobe binary.
  # Defaults to the first ffprobe binary found in the PATH.
  #
  # Raises `FFMPEG::Error` if no ffprobe binary can be found.
  def self.ffprobe_binary : String
    @@mutex.synchronize { @@ffprobe_binary ||= which("ffprobe") }
  end

  # Returns the version of the ffprobe binary (e.g. `"4.4.6"`, `"8.0"`),
  # or `nil` if the version cannot be determined.
  def self.ffprobe_version : String?
    @@mutex.synchronize do
      @@ffprobe_version ||= begin
        stdout, _, _ = FFMPEG::IO.capture3(ffprobe_binary, ["-version"])
        stdout[/ffprobe version (\d+\.\d+(?:\.\d+)?)/i, 1]?
      end
    end
  end

  # Returns `true` if the ffprobe version matches the given pattern.
  # A `String` pattern matches as a version prefix, a `Regex` via `=~`.
  def self.ffprobe_version?(pattern : String | Regex) : Bool
    version_matches?(ffprobe_version, pattern)
  end

  # Safely captures the standard output and the standard error of the
  # ffprobe command, bounded by the `.io_timeout` wall-clock cap.
  #
  # This cap is deliberate: `ffprobe` on a corrupted file can hang forever
  # without emitting any output, which would otherwise pin a worker slot.
  def self.ffprobe_capture3(args : Enumerable(String)) : {String, String, Process::Status}
    command = ffprobe_binary
    logger.debug { "ffprobe #{Process.quote(args.to_a)}" }
    FFMPEG::IO.capture3(command, args.to_a)
  end

  # :ditto:
  def self.ffprobe_capture3(*args : String) : {String, String, Process::Status}
    ffprobe_capture3(args.to_a)
  end

  # Starts a new ffprobe process, yielding each line of its standard error
  # under inactivity supervision, and returns the captured standard output
  # and the process status (see `FFMPEG::IO.popen3`).
  def self.ffprobe_popen3(
    args : Enumerable(String) = [] of String,
    overall : Float64? = nil,
    inactivity : Float64? = FFMPEG::IO.timeout,
    & : String ->
  ) : {String, Process::Status}
    command = ffprobe_binary
    logger.debug { "ffprobe #{Process.quote(args.to_a)}" }
    FFMPEG::IO.popen3(command, args.to_a, overall: overall, inactivity: inactivity) do |line|
      yield line
    end
  end

  # Returns the path to the exiftool binary,
  # or `nil` if exiftool is not found in the PATH.
  def self.exiftool_binary : String?
    @@mutex.synchronize do
      unless @@exiftool_checked
        @@exiftool_checked = true
        @@exiftool_binary = Process.find_executable("exiftool")
      end
      @@exiftool_binary
    end
  end

  # Sets the path to the exiftool binary (`nil` marks it as unavailable).
  #
  # Raises `FFMPEG::Error` if the given path is not an executable.
  def self.exiftool_binary=(path : String | Path?) : String?
    if !path.nil? && !File::Info.executable?(path.to_s)
      raise Error.new("The exiftool binary, '#{path}', is not executable")
    end

    @@mutex.synchronize do
      @@exiftool_checked = true
      @@exiftool_binary = path.try(&.to_s)
    end
  end

  # Safely captures the standard output and the standard error of the
  # exiftool command, bounded by the `.io_timeout` wall-clock cap.
  #
  # Raises `FFMPEG::Error` if no exiftool binary is available.
  def self.exiftool_capture3(args : Enumerable(String)) : {String, String, Process::Status}
    command = exiftool_binary || raise Error.new("The exiftool binary could not be found in the PATH")
    logger.debug { "exiftool #{Process.quote(args.to_a)}" }
    FFMPEG::IO.capture3(command, args.to_a)
  end

  # :ditto:
  def self.exiftool_capture3(*args : String) : {String, String, Process::Status}
    exiftool_capture3(args.to_a)
  end

  # Cross-platform way of finding an executable in the PATH.
  #
  # Raises `FFMPEG::Error` if the binary cannot be found.
  #
  # ```
  # FFMPEG.which("ffmpeg") # => "/usr/local/bin/ffmpeg"
  # ```
  def self.which(command : String) : String
    Process.find_executable(command) ||
      raise Error.new("The #{command} binary could not be found in the PATH")
  end

  private def self.version_matches?(version : String?, pattern : String | Regex) : Bool
    return false unless version

    case pattern
    in Regex  then pattern.matches?(version)
    in String then version.starts_with?(pattern)
    end
  end

  private def self.execute(
    command : String,
    args : Array(String),
    status : Status?,
    reporters : Array(Reporters::Output.class)?,
    timeout : Float64?,
    &block : Reporters::Output ->
  ) : Status
    status ||= Status.new
    chosen_reporters = reporters || self.reporters
    overall = timeout || self.timeout

    status.bind! do
      stdout, process_status =
        FFMPEG::IO.popen3(command, args, overall: overall, inactivity: FFMPEG::IO.timeout) do |line|
          reporter = chosen_reporters.find(&.match?(line))
          status.output.puts(line) if reporter.nil? || reporter.log?
          block.call(reporter.new(line)) if reporter
        end

      status.output << stdout if status.output.empty?
      process_status
    end
  end
end
