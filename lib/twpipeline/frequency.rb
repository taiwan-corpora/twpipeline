# frozen_string_literal: true

module TWPipeline
  module Frequency
    module_function

    def dispersion(counts, sizes)
      total = counts.values.sum.to_f
      corpus = sizes.values.sum.to_f
      return 0.0 if total.zero? || corpus.zero?

      0.5 * sizes.sum { |part, size| (counts.fetch(part, 0) / total - size / corpus).abs }
    end

    def each_key(path)
      return to_enum(:each_key, path) unless block_given?

      current = nil
      parts = Hash.new(0)

      Pathname(path).each_line do |line|
        count, key, part = line.chomp.split("\t")
        if key != current && !current.nil?
          yield [current, parts]
          parts = Hash.new(0)
        end

        current = key
        parts[part] += count.to_i
      end

      yield [current, parts] unless current.nil?
    end

    def table(path, sizes)
      each_key(path).map do |key, parts|
        total = parts.values.sum
        {
          key: key,
          frequency: total,
          dispersion: dispersion(parts, sizes),
          adjusted: (total * (1 - dispersion(parts, sizes))).round(2),
          parts: parts.length
        }
      end
    end
  end
end
