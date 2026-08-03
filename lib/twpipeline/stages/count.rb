# frozen_string_literal: true

module TWPipeline
  module Stages
    class Count < Stage
      register("09_count", 9)

      DEFAULT_ORDERS = [1, 2, 3, 4].freeze

      def call(input, output)
        sinks = {}
        pipelines = orders.to_h { |order| [order, sink(order, sinks)] }
        records = 0

        Jsonl.each(input) do |record|
          records += 1
          units = units_of(record)
          part = part_of(record)
          orders.each do |order|
            emit(units, order) { |gram| pipelines.fetch(order).call(part ? "#{gram}\t#{part}" : gram) }
          end
        end

        results = close(sinks)
        output.puts(Jsonl.dump({records: records, orders: results}))
        {records: records, orders: results}
      end

      private

      def orders = @orders ||= Array(options.fetch(:orders, DEFAULT_ORDERS)).map(&:to_i).sort

      def floor = options.fetch(:floor, 1).to_i

      def unit = options.fetch(:unit, "token")

      def once_per = options[:once_per]&.to_s

      def part_of(record)
        return options[:parts]&.then { |field| record[field.to_sym] } if once_per.nil?

        record[once_per.to_sym] || record[:doc] || record[:id]
      end

      def directory = Pathname(options.fetch(:out, TWPipeline.work.join("counts"))).tap(&:mkpath)

      def units_of(record)
        case unit
        in "token"
          Array(record[:tokens])
        in "char"
          record.fetch(:text, "").chars
        in other
          raise Error, "unknown unit: #{other}"
        end
      end

      def emit(units, order)
        return if units.length < order

        joiner = unit == "token" ? " " : ""
        units.each_cons(order) { |gram| yield gram.join(joiner) }
      end

      def sink(order, sinks)
        path = directory.join("#{unit}_#{order}gram.tsv")
        holder = {path: path, thread: nil, writer: nil}
        reader, writer = IO.pipe
        holder[:writer] = writer
        holder[:thread] = Thread.new do
          Sorting.tally(path, floor: floor, resources: resources, collapse: !once_per.nil?) do |push|
            reader.each_line { |line| push.call(line.chomp) }
          end
        end
        sinks[order] = holder

        -> (gram) { writer.puts(gram) }
      end

      def close(sinks)
        sinks.transform_values do |holder|
          holder.fetch(:writer).close
          result = holder.fetch(:thread).value
          {path: holder.fetch(:path).to_s}.merge(result)
        end
      end
    end
  end
end
