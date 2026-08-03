#!/usr/bin/env ruby
# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../../twfilter/lib", __dir__))

require "twpipeline"

HEADER = <<~TEXT
  # Benchmarks

  All figures were measured on a single machine: **MacBook Pro 16" (2026), Apple M5 Max,
  18 cores (6 Super + 12 Performance per `hw.perflevel`), 128 GB unified memory, 2 TB NVMe**.
  No cluster, no accelerator, no external service.

  Wall time, CPU seconds and peak resident size are recorded by every stage into
  `work/benchmarks.jsonl` via `getrusage(2)`; `cores` is CPU seconds divided by wall
  seconds, i.e. the mean parallelism actually achieved. Volumes are record counts, never
  the records themselves: this file carries no corpus material and no source text, so it
  is publishable regardless of the license of the material measured.

TEXT

COUNT = lambda do |row, keys|
  value = keys.filter_map { |key| row[key] }.first
  value ? value.to_s.reverse.scan(/\d{1,3}/).join(" ").reverse : "—"
end

COLUMNS = {
  "label" => -> (row) { row["label"] },
  "wall s" => -> (row) { format("%.1f", row["seconds"]) },
  "cpu s" => -> (row) { format("%.0f", row["cpu_seconds"]) },
  "cores" => -> (row) { format("%.1f", row["cores_used"]) },
  "peak RSS" => -> (row) { format("%.1f GB", row["peak_rss_bytes"] / 1024.0 ** 3) },
  "in" => -> (row) { COUNT.call(row, %w[read documents records sentences inputs]) },
  "out" => -> (row) { COUNT.call(row, %w[written sentences kept types rows]) }
}.freeze

rows = TWPipeline::Bench.path.each_line.map { |line| JSON.parse(line) }
abort("no benchmarks recorded at #{TWPipeline::Bench.path}") if rows.empty?

groups = rows.group_by { |row| row["label"].split(":").first }

body = groups
  .map { |group, entries|
    header = "| #{COLUMNS.keys.join(" | ")} |\n|#{COLUMNS.keys.map { " --- " }.join("|")}|"
    lines = entries.last(30).map { |row| "| #{COLUMNS.each_value.map { |fn| fn.call(row) }.join(" | ")} |" }
    "## #{group}\n\n#{header}\n#{lines.join("\n")}\n"
  }
  .join("\n")

path = Pathname(File.expand_path("../BENCHMARKS.md", __dir__))
path.write("#{HEADER}#{body}")
warn("#{path} — #{rows.length} samples in #{groups.size} groups")
