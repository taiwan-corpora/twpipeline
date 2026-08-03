# frozen_string_literal: true

module TWPipeline
  module Stages
    class Evidence < Stage
      register("06_evidence", 6)

      BATCH = 20_000

      def call(input, output)
        blocks = 0
        kept = 0
        dropped = 0
        batch = []

        flush = lambda do
          Parallel.map(batch, workers: resources.cores) { |records| judge(records) }.each do |verdict|
            blocks += 1
            verdict.each do |record|
              record[:ok] == false ? dropped += 1 : kept += 1
              output.puts(Jsonl.dump(record)) unless drop? && record[:ok] == false
            end
          end

          batch = []
        end

        each_block(input) do |records|
          batch << records
          flush.call if batch.length >= BATCH
        end

        flush.call if batch.any?

        {blocks: blocks, kept: kept, dropped: dropped}
      end

      private

      def key(record) = options.fetch(:group, "doc").then { |field| record[field.to_sym] }

      def size = options.fetch(:block, TWFilter::Block::SIZE).to_i

      def each_block(input)
        current = nil
        buffer = []

        Jsonl.each(input) do |record|
          identity = key(record)
          if (identity != current && !buffer.empty?) || buffer.length >= size
            yield buffer
            buffer = []
          end

          current = identity
          buffer << record
        end

        yield buffer unless buffer.empty?
      end

      def judge(records)
        rejected = records.count { |record| record[:ok] == false }
        evidence = TWFilter::Evidence.count(records.map { |record| record.fetch(:text, "") }.join)
        required = policy.evidence_per_100 * records.length / 100.0
        contaminated = rejected > policy.block_tolerance * records.length
        finding = block_finding(contaminated, evidence, required)

        records.map { |record| finding ? flag(record, [finding]) : record.merge(evidence: evidence) }
      end

      def block_finding(contaminated, evidence, required)
        return TWFilter::Finding.new(check: :block, code: :contaminated_block) if contaminated
        return nil if evidence >= required

        TWFilter::Finding.new(check: :block, code: :no_taiwan_evidence, detail: format("%.2f", evidence))
      end
    end
  end
end
