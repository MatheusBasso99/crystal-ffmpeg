require "random/secure"

require "../command_args"

module FFMPEG
  class CommandArgs < RawCommandArgs
    # A Composable holds named blocks of argument composition that can be
    # mixed into command arguments with `FFMPEG::RawCommandArgs#use`.
    #
    # Where the Ruby gem uses modules with an included `compose` class macro,
    # the Crystal port models a composable as a value: create one and
    # register blocks on it, typically assigning it to a constant.
    #
    # ```
    # MyCommandArgs = FFMPEG::CommandArgs::Composable.new
    #   .compose(:h264) { |args| args.video_codec_name("libx264") }
    #   .compose(:aac) { |args| args.audio_codec_name("aac") }
    #
    # args = FFMPEG::CommandArgs.compose(media) do
    #   use MyCommandArgs, only: :h264
    # end
    # args.to_s # => "-c:v libx264"
    # ```
    class Composable
      # The registered blocks by name, in insertion order.
      getter blocks = {} of String => Proc(CommandArgs, Nil)

      # Registers a block of argument composition under the given name
      # (a random name is generated when none is given). Returns `self`
      # so registrations can be chained.
      def compose(name : String | Symbol = Random::Secure.hex(4), &block : CommandArgs ->) : self
        @blocks[name.to_s] = block
        self
      end
    end
  end
end
