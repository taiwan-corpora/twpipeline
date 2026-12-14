# frozen_string_literal: true

module TWPipeline
  module Stages
    class Ingest < Stage
      register("01_ingest", 1)

      THRESHOLDS = {
        excluded_machine_translation: 0.4,
        withheld_machine_translation: 0.3,
        withheld_promotion: 0.7
      }.freeze

      def call(input, output)
        counts = Hash.new(0)

        reader(input) do |io|
          io.each_line do |line|
            counts[:read] += 1
            url = source.url_of(line)
            unit = url && source.unit_of(url)
            next if unit.nil?

            counts[:gated] += 1
            record = source.build(line, unit)
            verdict = register_verdict(record.fetch(:registers))
            counts[verdict] += 1
            next if verdict == :excluded

            output.puts(Jsonl.dump(record.merge(withheld: verdict != :kept)))
            counts[:written] += 1
          end
        end

        counts.to_h
      end

      private

      def register_verdict(registers)
        machine_translation = registers.fetch("MT")
        return :excluded if machine_translation >= threshold(:excluded_machine_translation)
        return :withheld_machine_translation if machine_translation >= threshold(:withheld_machine_translation)
        return :withheld_promotion if registers.fetch("IP") >= threshold(:withheld_promotion)

        :kept
      end

      def source
        @source ||= case options.fetch(:source, "hplt")
        in "hplt"
          Sources::HPLT.new
        in unknown
          raise Error, "unknown source: #{unknown}"
        end
      end

      def reader(input, &block)
        path = options[:input]
        path ? Sources::HPLT.open(path, &block) : block.call(input)
      end
    end
  end
end
