# frozen_string_literal: true

require "json"
require "pathname"
require "time"

module TWPipeline
  module Bench
    Sample = Data.define(:label, :seconds, :cpu_seconds, :peak_rss_bytes, :facts) do
      def cores_used = seconds.zero? ? 0.0 : cpu_seconds / seconds

      def to_h
        {
          label: label,
          seconds: seconds.round(3),
          cpu_seconds: cpu_seconds.round(3),
          cores_used: cores_used.round(2),
          peak_rss_bytes: peak_rss_bytes
        }.merge(facts)
      end
    end

    module_function

    def path = Pathname(ENV.fetch("TWP_BENCHMARKS", TWPipeline.work.join("benchmarks.jsonl").to_s))

    def measure(label, **facts)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      cpu_before = cpu_seconds
      result = yield
      sample = Sample.new(
        label: label,
        seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
        cpu_seconds: cpu_seconds - cpu_before,
        peak_rss_bytes: peak_rss,
        facts: facts.merge(result.is_a?(Hash) ? result : {})
      )
      record(sample)
      sample
    end

    def cpu_seconds
      times = Process.times
      times.utime + times.stime + times.cutime + times.cstime
    end

    def peak_rss = Rusage.peak

    def record(sample)
      path.dirname.mkpath
      path.open("a") { |io| io.puts(JSON.generate({at: Time.now.utc.iso8601}.merge(sample.to_h))) }
      sample
    end
  end
end
