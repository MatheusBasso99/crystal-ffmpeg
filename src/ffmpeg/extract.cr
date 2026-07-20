require "json"

module FFMPEG
  # :nodoc:
  #
  # Internal helpers for extracting typed values out of ffprobe's JSON
  # metadata. ffprobe frequently encodes numbers as strings (`"size":
  # "4623227"`) and omits keys entirely, so every extractor is nil-tolerant.
  module Extract
    def self.value(any : ::JSON::Any?, key : String) : ::JSON::Any?
      any.try(&.as_h?).try(&.[key]?)
    end

    def self.string?(any : ::JSON::Any?, key : String) : String?
      value(any, key).try(&.as_s?)
    end

    def self.int64?(any : ::JSON::Any?, key : String) : Int64?
      extracted = value(any, key)
      return unless extracted

      extracted.as_i64? || extracted.as_f?.try(&.to_i64) || extracted.as_s?.try(&.to_i64?)
    end

    def self.int32?(any : ::JSON::Any?, key : String) : Int32?
      int64?(any, key).try(&.to_i32)
    end

    def self.float64?(any : ::JSON::Any?, key : String) : Float64?
      extracted = value(any, key)
      return unless extracted

      extracted.as_f? || extracted.as_s?.try(&.to_f64?)
    end
  end
end
