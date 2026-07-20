module FFMPEG
  # Arbitrary user-supplied metadata attached to presets, transcoders
  # and remuxers (a JSON-like recursive value).
  alias Metadata = String | Int32 | Int64 | Float64 | Bool |
                   Array(Metadata) | Hash(String, Metadata)
end
