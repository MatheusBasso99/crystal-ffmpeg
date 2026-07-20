# crystal-ffmpeg: a Crystal port of the `ruby-ffmpeg` gem — a wrapper around
# the ffmpeg and ffprobe binaries for reading multimedia metadata and
# transcoding media.
#
# See the `FFMPEG` module for configuration and the main entry points:
# `FFMPEG::Media`, `FFMPEG::Transcoder`, `FFMPEG::Preset`, `FFMPEG::Presets`,
# `FFMPEG::Filters`, `FFMPEG::Reporters`, `FFMPEG::Remuxer` and
# `FFMPEG::DASH::Manifest`.
require "./ffmpeg"
require "./ffmpeg/version"
require "./ffmpeg/errors"
require "./ffmpeg/rational"
require "./ffmpeg/extract"
require "./ffmpeg/io"
require "./ffmpeg/status"
require "./ffmpeg/metadata"
require "./ffmpeg/stream"
require "./ffmpeg/media"
require "./ffmpeg/filter"
require "./ffmpeg/filters/format"
require "./ffmpeg/filters/fps"
require "./ffmpeg/filters/grayscale"
require "./ffmpeg/filters/scale"
require "./ffmpeg/filters/set_dar"
require "./ffmpeg/filters/set_sar"
require "./ffmpeg/filters/silence_detect"
require "./ffmpeg/filters/split"
require "./ffmpeg/raw_command_args"
require "./ffmpeg/command_args"
require "./ffmpeg/command_args/composable"
require "./ffmpeg/command_args/color_space_injection"
require "./ffmpeg/command_args/network_streaming"
require "./ffmpeg/reporters/output"
require "./ffmpeg/reporters/progress"
require "./ffmpeg/reporters/silence"
require "./ffmpeg/preset"
require "./ffmpeg/presets/aac"
require "./ffmpeg/presets/h264"
require "./ffmpeg/presets/dash"
require "./ffmpeg/presets/dash/aac"
require "./ffmpeg/presets/dash/h264"
require "./ffmpeg/transcoder"
require "./ffmpeg/remuxer"
require "./ffmpeg/dash"
