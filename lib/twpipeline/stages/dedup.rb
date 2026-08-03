# frozen_string_literal: true

require "digest"

module TWPipeline
  module Stages
    class Dedup < Stage
      register("07_dedup", 7)

      MASK = (1 << 62) - 1

      def call(input, output)
        seen = Set.new
        hosts = Hash.new { |memo, key| memo[key] = Set.new }
        read = 0
        written = 0
        repeats = 0

        Jsonl.each(input) do |record|
          read += 1
          key = fingerprint(record.fetch(:text, ""))
          hosts[key] << record[:host] if record[:host] && hosts[key].size < ubiquity

          if seen.add?(key)
            written += 1
            output.puts(Jsonl.dump(record))
          else
            repeats += 1
            output.puts(Jsonl.dump(reject(record, [duplicate]))) unless drop?
          end
        end

        boilerplate = hosts.count { |_, group| group.size >= ubiquity }
        {read: read, written: written, duplicates: repeats, types: seen.size, boilerplate_types: boilerplate}
      end

      private

      def ubiquity = options.fetch(:ubiquity, 5).to_i

      def duplicate = TWFilter::Finding.new(check: :dedup, code: :duplicate)

      def fingerprint(text) = Digest::SHA256.digest(text).unpack1("Q>") & MASK
    end
  end
end
