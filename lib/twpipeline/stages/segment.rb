# frozen_string_literal: true

module TWPipeline
  module Stages
    class Segment < Stage
      register("03_segment", 3)

      def call(input, output)
        counts = Parallel.pipe(input, output, workers: resources.cores) do |line|
          stripped = line.strip
          next nil if stripped.empty?

          split(Jsonl.parse(stripped)).map { |record| Jsonl.dump(record) }
        end

        {documents: counts.fetch(:read), sentences: counts.fetch(:written)}
      end

      private

      def split(record)
        TWFilter::Sentences
          .split(record.fetch(:text, ""), clause: options.fetch(:clause, true))
          .each_with_index
          .filter_map { |text, index| sentence(record, text, index) }
      end

      CARRIED = %i[source host gate register].freeze

      def sentence(record, text, index)
        subject = TWFilter::Subject.new(text, policy: policy)
        findings = TWFilter::Checks::Shape.call(subject)
        return nil if drop? && findings.any?(&:reject?)

        flag(
          record.slice(*CARRIED).merge(
            id: "#{record[:id]}##{index}",
            doc: record[:id],
            index: index,
            han: subject.han,
            text: text,
            ok: true,
            findings: []
          ),
          findings
        )
      end
    end
  end
end
