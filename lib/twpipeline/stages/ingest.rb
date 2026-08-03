# frozen_string_literal: true

module TWPipeline
  module Stages
    class Ingest < Stage
      register("01_ingest", 1)

      def call(input, output)
        kept = 0
        residue = 0
        gates = Hash.new(0)
        sink = residue_path&.then { |path|
          path.dirname.mkpath
          path.open("w")
        }

        per_host = Hash.new(0)

        reader(input) do |io|
          source.each_record(io) do |record|
            gates[record[:gate]] += 1
            next if capped?(per_host, record)

            if record[:keep]
              kept += 1
              output.puts(Jsonl.dump(record.except(:keep)))
            elsif sink
              residue += 1
              sink.puts(Jsonl.dump(record.except(:keep)))
            end
          end
        end

        sink&.close
        {kept: kept, residue: residue, gates: gates}
      end

      private

      def host_cap = options[:host_cap]&.to_i

      def capped?(per_host, record)
        return false if host_cap.nil? || record[:host].nil?

        per_host[record[:host]] += 1
        per_host[record[:host]] > host_cap
      end

      def source
        @source ||= case options.fetch(:source, "hplt")
        in "hplt"
          Sources::HPLT.new(allowlist: Sources::HPLT.allowlist(options[:allowlist]))
        in unknown
          raise Error, "unknown source: #{unknown}"
        end
      end

      def residue_path = options[:residue]&.then { |path| Pathname(path) }

      def reader(input, &block)
        path = options[:input]
        path ? Sources::HPLT.open(path, &block) : block.call(input)
      end
    end
  end
end
