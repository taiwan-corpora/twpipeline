# frozen_string_literal: true

module TWPipeline
  module Stages
    class Evidence < Stage
      register("06_evidence", 6)

      REJECTED = "\"ok\":false"
      GROUP = "doc"
      THRESHOLDS = {block_tolerance: 0.01}.freeze

      def call(input, output)
        counts = Hash.new(0)

        Parallel.batches(each_block(input), size: GROUP_BYTES) do |blocks|
          Parallel.map(blocks, workers: resources.cores, weight: GROUP_BYTES) { |lines| judge(lines) }.each do |rows|
            counts[:blocks] += 1
            rows.each do |row|
              counts[row.include?(REJECTED) ? :rejected : :kept] += 1
              output.puts(row)
            end
          end
        end

        counts.to_h
      end

      private

      def group_field = /"#{options.fetch(:group, GROUP)}":("(?:[^"\\]|\\.)*")/

      def size = options.fetch(:block, TWFilter::Block::SIZE).to_i

      def tolerance = options.fetch(:block_tolerance) { threshold(:block_tolerance) }.to_f

      def each_block(input)
        return to_enum(:each_block, input) unless block_given?

        field = group_field
        current = nil
        buffer = []
        candidates = 0

        input.each_line do |line|
          next if line.strip.empty?

          identity = line[field, 1]
          candidate = !line.include?(REJECTED)
          if !buffer.empty? && (identity != current || (candidate && candidates >= size))
            yield buffer
            buffer = []
            candidates = 0
          end

          current = identity
          buffer << line
          candidates += 1 if candidate
        end

        yield buffer unless buffer.empty?
      end

      def judge(lines)
        records = lines.map { |line| Jsonl.parse(line) }
        candidates = records.reject { |record| record[:ok] == false }
        evidence = candidates.sum { |record|
          TWFilter::Evidence.count(record.fetch(:text, ""), dominance: policy.evidence_dominance)
        }
        required = policy.evidence_per_100 * candidates.length / 100.0
        contaminated = records.count { |record| record[:ok] == false } > tolerance * records.length
        finding = block_finding(contaminated, evidence, required)

        records.map { |record| Jsonl.dump(finding ? flag(record, [finding]) : record.merge(evidence: evidence)) }
      end

      def block_finding(contaminated, evidence, required)
        return TWFilter::Finding.new(check: :block, code: :contaminated_block) if contaminated
        return nil if evidence >= required

        TWFilter::Finding.new(check: :block, code: :no_taiwan_evidence, detail: format("%.2f", evidence))
      end
    end
  end
end
