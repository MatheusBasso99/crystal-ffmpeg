require "./errors"

module FFMPEG
  # The IO module provides supervised primitives for spawning `ffmpeg`,
  # `ffprobe` and `exiftool` subprocesses and consuming their output.
  #
  # Every subprocess is bounded (see `FFMPEG::TimeoutError`) so that a
  # corrupted or malformed input can never hang a worker indefinitely:
  #
  # * `.capture3` applies a **total wall-clock cap** — commands like
  #   `ffprobe -show_format` emit nothing until they finish, so only a cap on
  #   the whole call can catch a hang.
  # * `.popen3` applies an **inactivity timeout** — `ffmpeg` streams progress
  #   lines on stderr, so the timer is reset on every line and trips after
  #   `.timeout` seconds of silence — plus an optional overall deadline
  #   (see `FFMPEG.timeout`).
  #
  # On any timeout the child is killed with `SIGKILL` and reaped before the
  # error is raised, leaving no zombie processes behind. All supervision is
  # built on `Channel`, `select` and plain `spawn`, and is safe under
  # parallel execution contexts (fibers may resume on different threads).
  module IO
    # The default I/O timeout in seconds.
    DEFAULT_TIMEOUT = 30.0

    @@timeout : Float64? = DEFAULT_TIMEOUT
    @@encoding = "UTF-8"

    # Returns the I/O timeout in seconds (defaults to 30).
    #
    # For `.capture3` this is the total wall-clock cap; for `.popen3` it is
    # the inactivity timeout between output lines. Set to `nil` to disable.
    def self.timeout : Float64?
      @@timeout
    end

    # Sets the I/O timeout in seconds (`nil` disables it).
    def self.timeout=(value : Seconds?) : Float64?
      @@timeout = value.try(&.to_f64)
    end

    # Returns the encoding used to decode subprocess output (defaults to `"UTF-8"`).
    def self.encoding : String
      @@encoding
    end

    # Sets the encoding used to decode subprocess output.
    def self.encoding=(encoding : String) : String
      @@encoding = encoding
    end

    # Decodes raw subprocess output into a valid UTF-8 string using the
    # configured `.encoding`, replacing or skipping invalid byte sequences
    # (the equivalent of the Ruby gem's `FFMPEG::IO.encode!`).
    def self.decode(data : Bytes) : String
      if encoding.compare("UTF-8", case_insensitive: true).zero?
        String.new(data).scrub
      else
        io = ::IO::Memory.new(data)
        io.set_encoding(encoding, invalid: :skip)
        io.gets_to_end
      end
    end

    # :ditto:
    def self.decode(io : ::IO::Memory) : String
      decode(io.to_slice)
    end

    # Scrubs a string of invalid byte sequences using the configured `.encoding`.
    def self.encode(string : String) : String
      decode(string.to_slice)
    end

    # Runs the given command and captures stdout, stderr, and the process
    # status, decoding the output using the configured `.encoding`.
    #
    # The whole call is bounded by *timeout* seconds of **wall-clock time**
    # (defaults to `.timeout`, `nil` disables the cap): commands like
    # `ffprobe` on a corrupted file may hang forever without emitting a byte,
    # so an inactivity timer would never trip. On expiry the child is killed
    # and reaped, then `FFMPEG::TimeoutError` is raised.
    def self.capture3(
      command : String,
      args : Enumerable(String) = [] of String,
      timeout : Float64? = self.timeout,
    ) : {String, String, Process::Status}
      deadline = timeout.try { |value| Time.instant + value.seconds }
      process = spawn_process(command, args)
      stdout = ::IO::Memory.new
      stderr = ::IO::Memory.new
      signals = Channel(Nil).new(2)
      spawn_reader(process.output, stdout, signals)
      spawn_reader(process.error, stderr, signals)

      join_readers(process, signals, 2, deadline) { expired_message(command, timeout) }
      status = reap(process, deadline) { expired_message(command, timeout) }
      {decode(stdout), decode(stderr), status}
    end

    # Runs the given command, yielding each line of its standard error as it
    # is produced (lines are split on `\r` or `\n`, chomped, and decoded with
    # the configured `.encoding`). Returns the captured standard output and
    # the process status.
    #
    # The stream is bounded by an *inactivity* timeout (defaults to
    # `.timeout`, `nil` disables it) which resets on every line — `ffmpeg`
    # emits progress on stderr, so silence means a hang — and by an optional
    # *overall* wall-clock cap. On expiry the child is killed and reaped,
    # then `FFMPEG::TimeoutError` is raised.
    def self.popen3(
      command : String,
      args : Enumerable(String) = [] of String,
      overall : Float64? = nil,
      inactivity : Float64? = timeout,
      & : String ->
    ) : {String, Process::Status}
      deadline = overall.try { |value| Time.instant + value.seconds }
      process = spawn_process(command, args)
      stdout = ::IO::Memory.new
      signals = Channel(Nil).new(2)
      spawn_reader(process.output, stdout, signals)
      lines = Channel(String).new(64)
      spawn_line_reader(process.error, lines, signals)

      begin
        while line = receive_line(lines, command, overall, inactivity, deadline)
          yield line
        end
      rescue ex
        lines.close
        kill(process)
        close_pipes(process)
        2.times { signals.receive }
        process.wait
        raise ex
      end

      join_readers(process, signals, 2, deadline) { expired_message(command, overall) }
      status = reap(process, deadline) { expired_message(command, overall) }
      {decode(stdout), status}
    end

    # Receives the next line from the reader channel, bounded by the
    # *inactivity* timeout (which resets on every line) and the overall
    # *deadline*. Returns `nil` once the stream is exhausted; raises
    # `FFMPEG::TimeoutError` when either budget expires.
    private def self.receive_line(
      lines : Channel(String),
      command : String,
      overall : Float64?,
      inactivity : Float64?,
      deadline : Time::Instant?,
    ) : String?
      remaining = deadline.try { |value| value - Time.instant }
      if remaining && remaining <= Time::Span.zero
        raise TimeoutError.new(expired_message(command, overall))
      end

      span =
        if wait = inactivity
          remaining ? {wait.seconds, remaining}.min : wait.seconds
        else
          remaining
        end

      return lines.receive? unless span

      select
      when line = lines.receive?
        line
      when timeout(span)
        if (limit = deadline) && Time.instant >= limit
          raise TimeoutError.new(expired_message(command, overall))
        end
        raise TimeoutError.new(
          "`#{command}` produced no output for #{inactivity} seconds and was killed"
        )
      end
    end

    private def self.spawn_process(command : String, args : Enumerable(String)) : Process
      Process.new(
        command,
        args,
        input: Process::Redirect::Close,
        output: Process::Redirect::Pipe,
        error: Process::Redirect::Pipe
      )
    end

    # Streams *input* into *output* from a fiber, signalling completion on
    # *signals*. Each reader writes into its own buffer, so readers never
    # share mutable state across fibers.
    private def self.spawn_reader(input : ::IO, output : ::IO::Memory, signals : Channel(Nil)) : Nil
      spawn do
        ::IO.copy(input, output)
      rescue ::IO::Error
      ensure
        signals.send(nil)
      end
    end

    # Reads *input* line by line (splitting on `\r` or `\n`) from a fiber,
    # sending each decoded line to *lines* and signalling completion on
    # *signals*. Closing *lines* stops the fiber promptly.
    private def self.spawn_line_reader(input : ::IO, lines : Channel(String), signals : Channel(Nil)) : Nil
      spawn do
        buffer = ::IO::Memory.new
        while byte = input.read_byte
          case byte
          when 0x0D_u8, 0x0A_u8
            unless buffer.empty?
              lines.send(decode(buffer))
              buffer.clear
            end
          else
            buffer.write_byte(byte)
          end
        end
        lines.send(decode(buffer)) unless buffer.empty?
      rescue ::IO::Error | Channel::ClosedError
      ensure
        lines.close
        signals.send(nil)
      end
    end

    # Waits for *count* reader fibers to reach end-of-file within *deadline*.
    # On expiry the child is killed (which closes the pipes and lets the
    # readers finish), the readers are drained, the child is reaped, and
    # `FFMPEG::TimeoutError` is raised.
    private def self.join_readers(
      process : Process,
      signals : Channel(Nil),
      count : Int32,
      deadline : Time::Instant?,
      & : -> String
    ) : Nil
      pending = count
      while pending > 0
        unless deadline
          signals.receive
          pending -= 1
          next
        end

        remaining = deadline - Time.instant
        expire(process, signals, pending) { yield } if remaining <= Time::Span.zero

        select
        when signals.receive
          pending -= 1
        when timeout(remaining)
          expire(process, signals, pending) { yield }
        end
      end
    end

    # Kills the child and closes the parent side of its pipes — closing is
    # essential because a grandchild process may keep the write ends open
    # even after the child is dead, which would otherwise block the readers
    # forever. The woken readers are then drained, the child is reaped, and
    # `FFMPEG::TimeoutError` is raised.
    private def self.expire(
      process : Process,
      signals : Channel(Nil),
      pending : Int32,
      & : -> String
    ) : NoReturn
      kill(process)
      close_pipes(process)
      pending.times { signals.receive }
      process.wait
      raise TimeoutError.new(yield)
    end

    # Closes the parent side of the child's pipes, waking any reader fibers
    # blocked on them (they rescue the resulting `IO::Error`).
    private def self.close_pipes(process : Process) : Nil
      process.close
    rescue ::IO::Error
    end

    # Reaps the child process, bounded by *deadline*. All pipes have reached
    # end-of-file by the time this is called, so a healthy child exits
    # immediately; the deadline guards the pathological case of a child that
    # closed its stdio but keeps running.
    private def self.reap(process : Process, deadline : Time::Instant?, & : -> String) : Process::Status
      return process.wait unless deadline

      waiter = Channel(Process::Status).new(1)
      spawn { waiter.send(process.wait) }

      remaining = deadline - Time.instant
      if remaining > Time::Span.zero
        select
        when status = waiter.receive
          return status
        when timeout(remaining)
        end
      end

      kill(process)
      waiter.receive
      raise TimeoutError.new(yield)
    end

    # Sends `SIGKILL` to the child if it still exists. Racing against a
    # concurrent exit is harmless: signalling a dead process is rescued.
    private def self.kill(process : Process) : Nil
      process.terminate(graceful: false) if process.exists?
    rescue RuntimeError
    end

    private def self.expired_message(command : String, timeout : Float64?) : String
      "`#{command}` did not exit within #{timeout} seconds and was killed"
    end
  end
end
