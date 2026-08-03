#!/usr/bin/env ruby
# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../../twfilter/lib", __dir__))

require "twpipeline"

TERMS = TWFilter::Tables.rows("foreign_topics.txt")
GATE = /"gate":"tld"/n
HOST = /"host":"([^"]*)"/n
TEXT = /"text":"((?:[^"\\]|\\.)*)"/n

TWPipeline.resources = TWPipeline::Resources.detect

def tally(lines)
  lines.each_with_object({}) do |line, counts|
    next unless line.match?(GATE)

    text = line[TEXT, 1] or next
    host = line[HOST, 1]
    TERMS.each do |term|
      next unless text.include?(term)

      entry = counts[term] ||= {docs: 0, hosts: {}}
      entry[:docs] += 1
      entry[:hosts][host] = true if host && entry[:hosts].size < 5000
    end
  end
end

totals = Hash.new { |memo, key| memo[key] = {docs: 0, hosts: {}} }
documents = 0

sample = TWPipeline::Bench.measure("audit:realia", terms: TERMS.length) do
  ARGV.each do |path|
    buffer = []
    flush = lambda do
      TWPipeline::Parallel.fold(buffer) { |lines| tally(lines) }.each do |partial|
        partial.each do |term, entry|
          totals[term][:docs] += entry[:docs]
          totals[term][:hosts].merge!(entry[:hosts])
        end
      end

      buffer = []
    end

    File.foreach(path) do |line|
      documents += 1 if line.match?(GATE)
      buffer << line
      flush.call if buffer.length >= 100_000
    end

    flush.call if buffer.any?
  end

  {tw_documents: documents}
end

puts(format("%-16s %10s %10s %10s   %s", "term", "docs", "hosts", "per 10k", "verdict"))
puts("-" * 78)
rows = TERMS.map do |term|
  entry = totals[term]
  [term, entry[:docs], entry[:hosts].size, entry[:docs] * 10_000.0 / documents]
end

rows.sort_by { |_, docs, _, _| -docs }.each do |term, docs, hosts, rate|
  verdict = if hosts >= 500
    "TAIWANESE — remove"
  elsif hosts >= 100
    "common in .tw — review"
  else
    "rare"
  end

  puts(format("%-16s %10d %10d %10.2f   %s", term, docs, hosts, rate, verdict))
end

puts
puts(format("gate=tld documents scanned: %d", documents))
warn(TWPipeline::Jsonl.dump(sample.to_h))

File.write(
  File.expand_path("../../work/hplt/realia_audit.tsv", __dir__),
  rows.map { |term, docs, hosts, rate| [term, docs, hosts, format("%.2f", rate)].join("\t") }.join("\n") + "\n"
)
