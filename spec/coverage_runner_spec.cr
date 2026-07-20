# Entry point for the kcov coverage build: pulls in every spec file so a
# single instrumented binary runs the whole suite.
#
#     crystal build --debug spec/coverage_runner_spec.cr -o bin/spec_runner
#     kcov --clean --include-path="$(pwd)/src" coverage ./bin/spec_runner
require "./spec_helper"
require "./ffmpeg_spec"
require "./ffmpeg/**"
