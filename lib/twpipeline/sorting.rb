# frozen_string_literal: true

require "shellwords"

module TWPipeline
  module Sorting
    module_function

    def program = @program ||= ENV["TWP_SORT"] || (system("command -v gsort > /dev/null 2>&1") ? "gsort" : "sort")

    def sort(*extra, resources: TWPipeline.resources)
      tmp = TWPipeline.work.join("tmp").tap(&:mkpath)
      [program, "-S", resources.sort_buffer, "--parallel", resources.cores.to_s, "-T", tmp.to_s, *extra].shelljoin
    end

    def unique_pipeline(floor:, resources:, collapse: false)
      head = if collapse
        ["LC_ALL=C #{sort("-u", resources: resources)}", "LC_ALL=C cut -f1"]
      else
        ["LC_ALL=C #{sort(resources: resources)}"]
      end

      [
        *head,
        "LC_ALL=C uniq -c",
        "LC_ALL=C sed -E 's/^ *([0-9]+) /\\1\t/'",
        "LC_ALL=C awk -F'\t' -v floor=#{floor.to_i} '$1 >= floor'",
        "LC_ALL=C #{sort("-t", "\t", "-k1,1nr", "-k2,2", resources: resources)}"
      ].join(" | ")
    end

    def tally(output_path, floor: 1, resources: TWPipeline.resources, collapse: false)
      Pathname(output_path).dirname.mkpath
      command = "#{unique_pipeline(floor: floor, resources: resources, collapse: collapse)} > #{output_path.to_s.shellescape}"
      written = 0

      IO.popen(command, "w") do |sink|
        yield(
          -> (key) {
            sink.puts(key)
            written += 1
          }
        )
      end

      raise Error, "sort pipeline failed: #{command}" unless $CHILD_STATUS.success?

      {keys_written: written, rows: Pathname(output_path).each_line.count}
    end
  end
end
