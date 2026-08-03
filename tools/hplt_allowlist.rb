#!/usr/bin/env ruby
# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__), File.expand_path("../../twfilter/lib", __dir__))

require "twpipeline"

MIN_DOCS = Integer(ENV.fetch("ALLOWLIST_MIN_DOCS", "5"))
MAX_DOCS = Integer(ENV.fetch("ALLOWLIST_MAX_DOCS", "20"))
MIN_EVIDENCE = Float(ENV.fetch("ALLOWLIST_MIN_EVIDENCE", "1.0"))
MAX_REJECT_RATE = Float(ENV.fetch("ALLOWLIST_MAX_REJECT_RATE", "0.0"))
ORIGIN = [TWFilter::Checks::Script, TWFilter::Checks::Lexicon].freeze
NATIVE = (TWFilter::Tables.rows("taiwan_grammar.txt") + TWFilter::Tables.rows("taiwan_particles.txt")).freeze

def native_evidence(text) = NATIVE.sum { |term| text.scan(term).length }

TWPipeline.warm_up
TWPipeline.resources = TWPipeline::Resources.detect

Tally = Struct.new(:docs, :han, :evidence, :rejects) do
  def self.blank = new(0, 0, 0, 0)

  def merge(other) = self
    .class
    .new(docs + other.docs, han + other.han, evidence + other.evidence, rejects + other.rejects)

  def evidence_per_100 = han.zero? ? 0.0 : evidence * 100.0 / han

  def reject_rate = docs.zero? ? 1.0 : rejects.fdiv(docs)

  def taiwanese? = docs >= MIN_DOCS && evidence_per_100 >= MIN_EVIDENCE && reject_rate <= MAX_REJECT_RATE
end

def inspect_batch(lines)
  lines.each_with_object({}) do |line, tally|
    record = TWPipeline::Jsonl.parse(line)
    host = record[:host] or next
    text = TWFilter.normalize(record.fetch(:text, ""))[0, 4000]
    subject = TWFilter::Subject.new(text, policy: TWFilter::Policy.corpus)
    rejected = ORIGIN.any? { |check| check.call(subject).any?(&:reject?) }

    tally[host] = (tally[host] || Tally.blank).merge(Tally.new(1, subject.han, native_evidence(text), rejected ? 1 : 0))
  end
end

totals = Hash.new { |memo, key| memo[key] = Tally.blank }
seen = Hash.new(0)
read = 0

sample = TWPipeline::Bench.measure("hplt:allowlist", inputs: ARGV.length) do
  ARGV.each do |path|
    buffer = []
    flush = lambda do
      TWPipeline::Parallel
        .fold(buffer) { |lines| inspect_batch(lines) }
        .each { |partial| partial.each { |host, value| totals[host] = totals[host].merge(value) } }
      buffer = []
    end

    File.foreach(path) do |line|
      read += 1
      host = line[/"host":"([^"]*)"/, 1]
      next if host.nil?

      seen[host] += 1
      next if seen[host] > MAX_DOCS

      buffer << line
      next if buffer.length < 200_000

      flush.call
    end

    flush.call if buffer.any?
  end

  kept = totals.select { |_, tally| tally.taiwanese? }
  {documents: read, hosts: totals.size, allowlisted: kept.size}
end

kept = totals.select { |_, tally| tally.taiwanese? }.sort_by { |host, _| host }
out = TWPipeline.work.join("hplt/taiwan_domains.txt")
out.dirname.mkpath
out.write("#{kept.map(&:first).join("\n")}\n")

report = TWPipeline.work.join("hplt/allowlist_report.tsv")
report.write(
  totals
    .sort_by { |_, tally| -tally.docs }
    .map { |host, tally|
      [
        host,
        tally.docs,
        tally.han,
        format("%.2f", tally.evidence_per_100),
        format("%.3f", tally.reject_rate),
        tally.taiwanese?
      ].join("\t")
    }
    .join("\n")
    .concat("\n")
)

warn(TWPipeline::Jsonl.dump(sample.to_h))
warn("allowlist -> #{out} (#{kept.size} hosts of #{totals.size})")
