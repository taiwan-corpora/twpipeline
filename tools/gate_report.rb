#!/usr/bin/env ruby
# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../../twfilter/lib", __dir__))

require "twpipeline"

STAGES = %w[03_segment 04_script 05_lexicon 06_evidence 07_dedup].freeze
GATE = /"gate":"([^"]*)"/n
HOST = /"host":"([^"]*)"/n

directory = Pathname(ARGV.fetch(0))

counts = STAGES
  .to_h do |stage|
    path = directory.join("#{stage}.jsonl")
    next [stage, nil] unless path.exist?

    tally = Hash.new(0)
    path.each_line { |line| tally[line[GATE, 1] || "?"] += 1 }
    [stage, tally]
  end
  .compact

gates = counts.values.flat_map(&:keys).uniq.sort
puts(format("%-12s %s", "stage", gates.map { |gate| format("%14s", gate) }.join))
counts.each do |stage, tally|
  puts(format("%-12s %s", stage, gates.map { |gate| format("%14d", tally[gate]) }.join))
end

first = counts.values.first
last = counts.values.last
puts
puts(
  format(
    "%-12s %s",
    "survival",
    gates
      .map { |gate|
        format("%13.1f%%", first[gate].zero? ? 0.0 : last[gate] * 100.0 / first[gate])
      }
      .join
  )
)

final = directory.join(STAGES.reverse.find { |stage| directory.join("#{stage}.jsonl").exist? } + ".jsonl")
hosts = Hash.new(0)
final.each_line { |line| hosts[line[HOST, 1]] += 1 }
ranked = hosts.sort_by { |_, count| -count }
total = ranked.sum(&:last)
puts
puts("surviving sentences: #{total} over #{ranked.size} hosts")
[10, 100, 1000].each do |cut|
  puts(format("  top %-5d %5.1f%%", cut, ranked.first(cut).sum(&:last) * 100.0 / total))
end

puts("  top hosts: #{ranked.first(8).map { |host, count| "#{host} (#{count})" }.join(", ")}")
