# frozen_string_literal: true

require "shellwords"

module TWPipeline
  module Sorting
    module_function

    def program = @program ||= ENV["TWP_SORT"] || (system("command -v gsort > /dev/null 2>&1") ? "gsort" : "sort")

    def sort(*extra, resources: TWPipeline.resources, share: 1)
      tmp = TWPipeline.work.join("tmp").tap(&:mkpath)
      buffer = resources.sort_buffer(share)
      flags = ["-S", buffer, "--parallel", resources.cores.to_s, "-T", tmp.to_s, *compression]
      "LC_ALL=C #{[program, *flags, *extra].shelljoin}"
    end

    def compression = @compression ||= system("command -v zstd > /dev/null 2>&1") ? ["--compress-program=zstd"] : []

    def unique_pipeline(floor:, resources:, collapse: false, inputs: [], share: 1)
      files = inputs.map(&:to_s)
      head = if collapse
        [sort("-u", *files, resources: resources, share: 2 * share), "LC_ALL=C cut -f1"]
      else
        [sort(*files, resources: resources, share: 2 * share)]
      end

      [
        *head,
        "LC_ALL=C uniq -c",
        "LC_ALL=C sed -E 's/^ *([0-9]+) /\\1\t/'",
        "LC_ALL=C awk -F'\t' -v floor=#{floor.to_i} '$1 >= floor'",
        sort("-t", "\t", "-k1,1nr", "-k2,2", resources: resources, share: 2 * share)
      ].join(" | ")
    end

    def shell(pipeline) = ["bash", "-c", "set -o pipefail; #{pipeline}"]

    def tally(output_path, floor: 1, resources: TWPipeline.resources, collapse: false, inputs: [], share: 1)
      Pathname(output_path).dirname.mkpath
      pipeline = unique_pipeline(floor: floor, resources: resources, collapse: collapse, inputs: inputs, share: share)
      command = shell("#{pipeline} > #{output_path.to_s.shellescape}")
      written = 0

      IO.popen(command, "w") do |sink|
        next unless block_given?

        yield(
          -> (key) {
            sink.puts(key)
            written += 1
          }
        )
      end

      check(command)

      {keys_written: written, rows: Pathname(output_path).each_line.count}
    rescue Errno::EPIPE
      check(command)
      raise Error, "sort pipeline closed its input: #{pipeline}"
    end

    def sorted(feed, resources: TWPipeline.resources, share: 1)
      command = shell(sort(resources: resources, share: share))
      result = IO.popen(command, "r+") do |pipe|
        feed.call(pipe)
        pipe.close_write
        yield pipe
      end

      check(command)
      result
    rescue Errno::EPIPE
      check(command)
      raise Error, "sort closed its input: #{command.last}"
    end

    def check(command)
      raise Error, "sort pipeline failed (#{$CHILD_STATUS}): #{command.last}" unless $CHILD_STATUS.success?
    end
  end
end
