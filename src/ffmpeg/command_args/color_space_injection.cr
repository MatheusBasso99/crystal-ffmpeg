require "./composable"

module FFMPEG
  class CommandArgs < RawCommandArgs
    # The ColorSpaceInjection composable contains logic for injecting
    # color space metadata into video streams by taking a wild guess at the
    # color space (uses bt709 for H.264 and HEVC).
    # This composable is best used as an input argument composer.
    # See https://trac.ffmpeg.org/ticket/11020 for more information.
    ColorSpaceInjection = Composable.new.compose(:color_space_injection) do |args|
      media = args.media
      next unless media.video_streams?
      next unless media.video_codec_name.in?("h264", "hevc")
      next unless media.color_space == "reserved"

      args.bitstream_filter(
        Filter.new(
          :video,
          "#{media.video_codec_name}_metadata",
          colour_primaries: 1,
          transfer_characteristics: 1,
          matrix_coefficients: 1
        )
      )
    end
  end
end
