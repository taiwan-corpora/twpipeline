#!/usr/bin/env ruby
# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../../twfilter/lib", __dir__))

require "twpipeline"

APP = ENV["TAIWANCARDS_DIR"]&.then { |dir| Pathname(dir) } ||
  abort("TAIWANCARDS_DIR must point at the application checkout carrying the reference corpora")
LEGACY = APP.join("corpora/lib")
SENTENCES = APP.join("data/corpora/sentences")

$LOAD_PATH.unshift(LEGACY.to_s)
require "origin_filter"

TWPipeline.warm_up
OriginFilter.simplified

def corpora = SENTENCES.glob("*.json").sort.map { |path|
  [path.basename(".json").to_s, JSON.parse(path.read).grep(String)]
}

def measure(lines)
  TWPipeline::Parallel
    .fold(lines) { |slice|
      slice.each_with_object({total: 0, twfilter: 0, legacy: 0, normalized: 0, codes: Hash.new(0)}) do |line, tally|
        normalized = TWFilter.normalize(line)
        report = TWFilter.examine(normalized)
        tally[:total] += 1
        tally[:twfilter] += 1 unless report.ok?
        tally[:legacy] += 1 unless OriginFilter.keep?(line)
        tally[:normalized] += 1 if normalized != line
        report.rejects.each { |finding| tally[:codes][finding.code] += 1 }
      end
    }
    .reduce { |left, right|
      {
        total: left[:total] + right[:total],
        twfilter: left[:twfilter] + right[:twfilter],
        legacy: left[:legacy] + right[:legacy],
        normalized: left[:normalized] + right[:normalized],
        codes: left[:codes].merge(right[:codes]) { |_, a, b| a + b }
      }
    }
end

rows = corpora.map do |slug, lines|
  sample = TWPipeline::Bench.measure("regression:#{slug}", sentences: lines.length) { measure(lines) }
  [slug, sample.facts]
end

puts(
  format("%-18s %9s %9s %9s %9s   %s", "source", "sentences", "twfilter", "legacy", "repunct", "top rejection reasons")
)
puts("-" * 110)
rows.each do |slug, facts|
  reasons = facts
    .fetch(:codes)
    .sort_by { |_, count| -count }
    .first(4)
    .map { |code, count| "#{code} #{(count * 100.0 / facts[:total]).round(2)}%" }
    .join(", ")
  puts(
    format(
      "%-18s %9d %8.2f%% %8.2f%% %8.2f%%   %s",
      slug,
      facts[:total],
      facts[:twfilter] * 100.0 / facts[:total],
      facts[:legacy] * 100.0 / facts[:total],
      facts[:normalized] * 100.0 / facts[:total],
      reasons
    )
  )
end

totals = rows.map(&:last).reduce { |left, right|
  {
    total: left[:total] + right[:total],
    twfilter: left[:twfilter] + right[:twfilter],
    legacy: left[:legacy] + right[:legacy]
  }
}
puts("-" * 110)
puts(
  format(
    "%-18s %9d %8.2f%% %8.2f%%",
    "ALL",
    totals[:total],
    totals[:twfilter] * 100.0 / totals[:total],
    totals[:legacy] * 100.0 / totals[:total]
  )
)

File.write(
  File.expand_path("../../work/regression.json", __dir__),
  JSON.pretty_generate(
    rows.to_h { |slug, facts|
      [slug, facts.transform_values { |value| value.is_a?(Hash) ? value.transform_keys(&:to_s) : value }]
    }
  )
)
