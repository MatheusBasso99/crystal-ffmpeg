require "./composable"

module FFMPEG
  class CommandArgs < RawCommandArgs
    # The NetworkStreaming composable contains some reconnection defaults
    # for network streaming operations.
    # This composable is best used as an input argument composer.
    NetworkStreaming = Composable.new.compose(:network_streaming) do |args|
      next unless args.media.remote?

      args.arg("reconnect", 1)
      args.arg("reconnect_streamed", 1)
      args.arg("reconnect_on_network_error", 1)
      args.arg("reconnect_on_http_error", "500,502,503,504")
      args.arg("reconnect_delay_max", 30)
    end
  end
end
