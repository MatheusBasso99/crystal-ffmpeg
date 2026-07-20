require "spec"
require "http/server"

require "../src/crystal-ffmpeg"

FIXTURE_DIR       = File.expand_path(File.join(__DIR__, "fixtures"))
FIXTURE_MEDIA_DIR = File.join(FIXTURE_DIR, "media")
TMP_DIR           = File.join(File.dirname(__DIR__), "tmp")

MOCK_FFMPEG  = File.join(FIXTURE_DIR, "bin", "mock-ffmpeg")
FAKE_FFPROBE = File.join(FIXTURE_DIR, "bin", "fake-ffprobe")

def fixture_file(*path : String) : String
  File.join(FIXTURE_DIR, *path)
end

def read_fixture_file(*path : String) : String
  File.read(fixture_file(*path))
end

def fixture_media_file(*path : String) : String
  File.join(FIXTURE_MEDIA_DIR, *path)
end

def remote_media_url(*path : String) : String
  "http://127.0.0.1:#{fixture_web_server_port}/#{path.join('/')}"
end

def tmp_file(basename : String? = nil, ext : String? = nil) : String
  filename = String.build do |name|
    name << (basename || "spec")
    name << '_' << Random::Secure.hex(6)
    name << '.' << ext if ext
  end
  File.join(TMP_DIR, filename)
end

# Points `FFMPEG.ffprobe_binary` at a replay script whose stdout/stderr are
# provided by the given strings, restoring the real binary afterwards.
def with_fake_ffprobe(stdout : String = "", stderr : String = "", exit_code : Int32 = 0, &)
  ENV["FAKE_FFPROBE_STDOUT"] = stdout
  ENV["FAKE_FFPROBE_STDERR"] = stderr
  ENV["FAKE_FFPROBE_EXIT"] = exit_code.to_s
  FFMPEG.ffprobe_binary = FAKE_FFPROBE
  yield
ensure
  ENV.delete("FAKE_FFPROBE_STDOUT")
  ENV.delete("FAKE_FFPROBE_STDERR")
  ENV.delete("FAKE_FFPROBE_EXIT")
  FFMPEG.ffprobe_binary = nil
end

# Like `with_fake_ffprobe`, but replays whole files.
def with_fake_ffprobe_files(stdout_file : String? = nil, stderr_file : String? = nil, &)
  ENV["FAKE_FFPROBE_STDOUT_FILE"] = stdout_file if stdout_file
  ENV["FAKE_FFPROBE_STDERR_FILE"] = stderr_file if stderr_file
  FFMPEG.ffprobe_binary = FAKE_FFPROBE
  yield
ensure
  ENV.delete("FAKE_FFPROBE_STDOUT_FILE")
  ENV.delete("FAKE_FFPROBE_STDERR_FILE")
  FFMPEG.ffprobe_binary = nil
end

# Builds a loaded `FFMPEG::Media` from a canned ffprobe JSON document.
def media_with_metadata(json : String, stderr : String = "") : FFMPEG::Media
  with_fake_ffprobe(stdout: json, stderr: stderr) do
    FFMPEG::Media.new("fake.bin")
  end
end

# Builds a canned ffprobe JSON document with the given format name,
# streams and format tags.
def ffprobe_json(format_name : String, streams : String = "[]", tags : String? = nil) : String
  format = String.build do |json|
    json << %({"format_name": ) << format_name.inspect
    json << %(, "tags": ) << tags if tags
    json << '}'
  end
  %({"format": #{format}, "streams": #{streams}})
end

# Points `FFMPEG.ffmpeg_binary` at a replay script whose stdout/stderr are
# provided by the given strings, restoring the real binary afterwards.
def with_fake_ffmpeg(stdout : String = "", stderr : String = "", exit_code : Int32 = 0, &)
  ENV["FAKE_FFPROBE_STDOUT"] = stdout
  ENV["FAKE_FFPROBE_STDERR"] = stderr
  ENV["FAKE_FFPROBE_EXIT"] = exit_code.to_s
  FFMPEG.ffmpeg_binary = FAKE_FFPROBE
  yield
ensure
  ENV.delete("FAKE_FFPROBE_STDOUT")
  ENV.delete("FAKE_FFPROBE_STDERR")
  ENV.delete("FAKE_FFPROBE_EXIT")
  FFMPEG.ffmpeg_binary = nil
end

# Points `FFMPEG.ffmpeg_binary` at the hanging mock-ffmpeg script,
# restoring the real binary afterwards.
def with_mock_ffmpeg(&)
  FFMPEG.ffmpeg_binary = MOCK_FFMPEG
  yield
ensure
  FFMPEG.ffmpeg_binary = nil
end

# Temporarily reconfigures `FFMPEG.io_timeout`.
def with_io_timeout(timeout : Float64?, &)
  previous = FFMPEG.io_timeout
  FFMPEG.io_timeout = timeout
  yield
ensure
  FFMPEG.io_timeout = previous
end

# A tiny fixture web server for the remote-media specs: serves the fixture
# media directory with byte-range support, plus `/unauthorized` (403) and
# `/moved/<file>` (302) endpoints, mirroring the Ruby gem's WEBrick setup.
class FixtureWebServer
  getter port : Int32

  def initialize
    @server = HTTP::Server.new { |context| handle(context) }
    @port = @server.bind_tcp("127.0.0.1", 0).port
    server = @server
    spawn { server.listen }
  end

  def stop : Nil
    @server.close
  end

  private def handle(context : HTTP::Server::Context) : Nil
    path = context.request.path
    if path.starts_with?("/unauthorized")
      context.response.status_code = 403
      context.response.print("Unauthorized")
    elsif path.starts_with?("/moved/")
      context.response.headers["Location"] = "/#{File.basename(path)}"
      context.response.status_code = 302
    else
      serve_file(context, File.join(FIXTURE_MEDIA_DIR, File.basename(path)))
    end
  end

  private def serve_file(context : HTTP::Server::Context, file : String) : Nil
    unless File.exists?(file)
      context.response.status_code = 404
      context.response.print("Not Found")
      return
    end

    size = File.size(file)
    context.response.headers["Accept-Ranges"] = "bytes"

    if range = context.request.headers["Range"]?.try(&.match(/bytes=(\d+)-(\d*)/))
      first = range[1].to_i64
      last = range[2].empty? ? size - 1 : range[2].to_i64
      last = size - 1 if last >= size
      context.response.status_code = 206
      context.response.headers["Content-Range"] = "bytes #{first}-#{last}/#{size}"
      context.response.content_length = last - first + 1
      File.open(file) do |io|
        io.seek(first)
        IO.copy(io, context.response, last - first + 1)
      end
    else
      context.response.content_length = size
      File.open(file) { |io| IO.copy(io, context.response) }
    end
  end
end

# Lazily starts (and later stops) the singleton `FixtureWebServer`.
module FixtureWebServerHolder
  @@instance : FixtureWebServer?

  def self.instance : FixtureWebServer
    @@instance ||= FixtureWebServer.new
  end

  def self.stop : Nil
    @@instance.try(&.stop)
  end
end

def fixture_web_server_port : Int32
  FixtureWebServerHolder.instance.port
end

FileUtils.rm_rf(TMP_DIR)
FileUtils.mkdir_p(TMP_DIR)

Spec.after_suite do
  FixtureWebServerHolder.stop
  FileUtils.rm_rf(TMP_DIR)
end
