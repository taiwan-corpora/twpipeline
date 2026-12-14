# frozen_string_literal: true

module TWPipeline
  module Stages
    class Dedup < Stage
      register("07_dedup", 7)

      LIVE = "0"
      WITHHELD = "1"
      REJECTED = "2"

      def call(input, output)
        counts = Hash.new(0)
        feed = -> (sort) {
          counts[:read] = Parallel.pipe(input, sort, workers: resources.cores) { |line| key(line) }[:read]
        }

        Sorting.sorted(feed, resources: resources) do |sorted|
          group = nil
          sorted.each_line do |line|
            unit, text, rank, doc, id, kind = line.chomp.split("\t", 6)
            next if group == [unit, text]

            group = [unit, text]
            counts[:sentences] += 1
            counts[rank] += 1
            output.puts(record(unit, text, rank, doc, id, kind))
          end
        end

        {
          read: counts[:read],
          sentences: counts[:sentences],
          live: counts[LIVE],
          withheld: counts[WITHHELD],
          rejected: counts[REJECTED]
        }
      end

      private

      def key(line)
        stripped = line.strip
        return nil if stripped.empty?

        record = Jsonl.parse(stripped)
        rank = if record[:ok] == false
          REJECTED
        else
          record[:withheld] ? WITHHELD : LIVE
        end

        [
          JSON.generate(record.fetch(:unit)),
          JSON.generate(record.fetch(:text)),
          rank,
          record.fetch(:doc),
          record.fetch(:id),
          record.fetch(:kind)
        ].join("\t")
      end

      def record(unit, text, rank, doc, id, kind)
        "{\"id\":#{JSON.generate(id)},\"doc\":#{JSON.generate(doc)},\"unit\":#{unit},\"kind\":#{JSON.generate(kind)}," +
          "\"text\":#{text},\"ok\":#{rank != REJECTED},\"withheld\":#{rank == WITHHELD},\"findings\":[]}"
      end
    end
  end
end
