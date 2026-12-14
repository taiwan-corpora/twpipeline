# frozen_string_literal: true

module TWPipeline
  module Stages
    class Operators < Stage
      register("10_operators", 10)

      THRESHOLDS = {
        operator_sentence_length: 12,
        operator_sentence_units: 50,
        operator_shared_sentences: 5,
        operator_mutual_share: 0.1,
        operator_copy_share: 0.2
      }.freeze

      def self.drops? = true

      def call(input, output)
        rewound(input) do |reread|
          sentences = Hash.new(0)
          pairs = shared_pairs(reread, sentences)
          operators = cluster(pairs, sentences)
          counts = reread.call do |io|
            Parallel.pipe(io, output, workers: resources.cores) { |line| annotate(line, operators) }
          end

          components = operators.values.tally

          counts.merge(
            units: sentences.length,
            operators: sentences.length - operators.length + components.length,
            merged_units: operators.length,
            largest: components.values.max || 1
          )
        end
      end

      private

      def annotate(line, operators)
        record = Jsonl.parse(line)
        return (drop? ? nil : line.chomp) if record[:ok] == false

        Jsonl.dump(record.merge(operator: operators.fetch(record[:unit], record[:unit])))
      end

      def shared_pairs(reread, sentences)
        table = TWPipeline.work.join("tmp", "pairs.#{Process.pid}.tsv")
        feed = lambda do |sort|
          reread.call do |io|
            Parallel.batches(io.each_line) do |lines|
              Parallel.map(lines, workers: resources.cores) { |line| long_sentence(line) }.each do |entry|
                next if entry.nil?

                text, unit = entry
                sentences[unit] += 1
                sort.puts("#{text}\t#{JSON.generate(unit)}")
              end
            end
          end
        end

        Sorting.tally(table, floor: threshold(:operator_shared_sentences), resources: resources, share: 2) do |push|
          Sorting.sorted(feed, resources: resources, share: 2) do |sorted|
            each_text_group(sorted) { |units| emit_pairs(units, push) }
          end
        end

        table.each_line.map do |line|
          count, first, second = line.chomp.split("\t", 3)
          [JSON.parse(first), JSON.parse(second), count.to_i]
        end

      ensure
        table&.delete if table&.exist?
      end

      def long_sentence(line)
        record = Jsonl.parse(line)
        return nil if record[:ok] == false || record[:text].length < threshold(:operator_sentence_length)

        [JSON.generate(record[:text]), record[:unit]]
      end

      def each_text_group(sorted)
        current = nil
        units = []
        sorted.each_line do |line|
          text, unit = line.chomp.split("\t", 2)
          if text != current
            yield units if units.length > 1
            current = text
            units = []
          end

          units << unit
        end

        yield units if units.length > 1
      end

      def emit_pairs(units, push)
        return if units.length > threshold(:operator_sentence_units)

        units.sort.combination(2) { |first, second| push.call("#{first}\t#{second}") }
      end

      def cluster(pairs, sentences)
        mutual, copies = classify(pairs, sentences)
        cluster_of = mutual_clusters(mutual, sentences.keys)
        clusters = cluster_of.keys.group_by { |unit| cluster_of[unit] }
        size = clusters.transform_values { |units| units.sum { |unit| sentences[unit] } }
        rank = clusters.to_h { |head, units| [head, [size[head], units.min.codepoints.map(&:-@)]] }
        parent = parents(copies, sentences, cluster_of, rank)
        root = -> (head) { parent.key?(head) ? root.(parent.fetch(head)) : head }
        trees = clusters.keys.group_by { |head| root.(head) }

        trees.each_with_object({}) do |(top, heads), operators|
          units = heads.flat_map { |head| clusters.fetch(head) }
          next if units.length < 2

          name = clusters.fetch(top).min
          units.each { |unit| operators[unit] = name }
        end
      end

      def classify(pairs, sentences)
        mutual = []
        copies = []
        pairs.each do |first, second, count|
          small, large = [sentences[first], sentences[second]].minmax
          if count >= threshold(:operator_mutual_share) * large
            mutual << [first, second]
          elsif count >= threshold(:operator_copy_share) * small
            copies << [first, second, count]
          end
        end

        [mutual, copies]
      end

      def mutual_clusters(links, units)
        parent = units.to_h { |unit| [unit, unit] }
        find = lambda do |unit|
          path = []
          until parent.fetch(unit) == unit
            path << unit
            unit = parent.fetch(unit)
          end

          path.each { |member| parent[member] = unit }
          unit
        end

        links.each do |first, second|
          a, b = find.(first), find.(second)
          parent[[a, b].max] = [a, b].min unless a == b
        end

        units.to_h { |unit| [unit, find.(unit)] }
      end

      def parents(copies, sentences, cluster_of, rank)
        shared = Hash.new { |table, key| table[key] = Hash.new(0) }
        copies.each do |first, second, count|
          copier, source = [first, second].sort_by { |unit| [sentences[unit], unit] }
          from = cluster_of.fetch(copier)
          to = cluster_of.fetch(source)
          shared[from][to] += count unless from == to
        end

        shared.each_with_object({}) do |(from, targets), parent|
          larger = targets.select { |to, _| (rank.fetch(to) <=> rank.fetch(from)) == 1 }
          parent[from] = larger.max_by { |to, count| [count, rank.fetch(to)] }.first if larger.any?
        end
      end
    end
  end
end
