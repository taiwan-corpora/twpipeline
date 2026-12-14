# frozen_string_literal: true

module TWPipeline
  module Stages
    class Count < Stage
      register("11_count", 11)

      DEFAULT_ORDERS = [1, 2, 3, 4].freeze
      DEFAULT_FLOOR = 20
      DEFAULT_UNIT = "token"
      DEFAULT_ONCE_PER = "operator"

      def self.orders_of(value) = Array(value).map(&:to_i).uniq.sort

      def call(input, output)
        spill = TWPipeline.work.join("tmp", "count.#{Process.pid}").tap(&:mkpath)
        counts = Hash.new(0)
        units = Set.new
        parts = Set.new

        tables = rewound(input) do |reread|
          orders.to_h do |order|
            batches = 0
            reread.call do |io|
              each_group_batch(io, once_per) do |batch|
                batches += 1
                Parallel
                  .fold(batch, workers: resources.cores, weight: GROUP_BYTES) { |groups|
                    emit(groups, order, spill.join("#{batches}-#{Process.pid}.#{order}"))
                  }
                  .each do |tally, seen_units, seen_parts|
                    next unless order == orders.first

                    tally.each { |key, value| counts[key] += value }
                    units.merge(seen_units)
                    parts.merge(seen_parts)
                  end
              end
            end

            inputs = spill.glob("*.#{order}")
            result = Sorting.tally(table(order), floor: floor, resources: resources, collapse: true, inputs: inputs)
            inputs.each(&:delete)
            [order, {path: table(order).to_s, rows: result.fetch(:rows)}]
          end
        end

        summary = {
          records: counts[:records],
          units: units.size,
          "#{once_per}s": parts.size,
          tokens: counts[:tokens],
          orders: tables
        }
        output.puts(Jsonl.dump(summary))
        summary
      ensure
        spill&.rmtree if spill&.exist?
      end

      private

      def orders = @orders ||= self.class.orders_of(options.fetch(:orders, DEFAULT_ORDERS))

      def floor = options.fetch(:floor, DEFAULT_FLOOR).to_i

      def unit = options.fetch(:unit, DEFAULT_UNIT)

      def once_per = options.fetch(:once_per, DEFAULT_ONCE_PER)

      def directory = Pathname(options.fetch(:out, TWPipeline.work.join("counts"))).tap(&:mkpath)

      def table(order) = directory.join("#{unit}_#{order}gram.tsv")

      def part_of(record) = record[once_per.to_sym] || record[:doc] || record[:id]

      def emit(groups, order, path)
        tally = Hash.new(0)
        units = Set.new
        parts = Set.new
        joiner = unit == "token" ? " " : ""

        path.open("w") do |sink|
          groups.each do |lines|
            keys = Set.new
            lines.each do |line|
              record = Jsonl.parse(line)
              next if record[:ok] == false

              part = part_of(record)
              runs = runs_of(record)
              units << record[:unit]
              parts << part
              tally[:records] += 1
              tally[:tokens] += runs.sum(&:length)
              runs.each { |run| run.each_cons(order) { |gram| keys << "#{gram.join(joiner)}\t#{part}" } }
            end

            keys.each { |key| sink.puts(key) }
          end
        end

        [tally, units, parts]
      end

      def runs_of(record)
        case unit
        in "token"
          Array(record[:tokens])
        in "char"
          Segmenter.runs(record.fetch(:text, "")).map(&:chars)
        in other
          raise Error, "unknown unit: #{other}"
        end
      end
    end
  end
end
