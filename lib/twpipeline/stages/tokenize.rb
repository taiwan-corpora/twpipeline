# frozen_string_literal: true

module TWPipeline
  module Stages
    class Tokenize < MapStage
      register("08_tokenize", 8)

      FIT_LINES = 200_000

      def call(input, output)
        head = []
        lines = input.each_line
        lines.each { |line|
          head << line
          break if head.length >= fit_lines
        }
        prime(head)

        Parallel.pipe(head.each + lines, output, workers: resources.cores) { |line| process(line) }
      end

      def transform(record) = record.merge(tokens: segmenter.call(record.fetch(:text, "")))

      private

      def fit_lines = options.fetch(:fit_lines, FIT_LINES).to_i

      def segmenter = @segmenter ||= Segmenter.load(vocabulary)

      def vocabulary
        options[:vocabulary] ||
          ENV["TWP_VOCABULARY"] ||
          raise(Error, "--vocabulary is required (JSON with \"words\" and \"chars\")")
      end

      def prime(head)
        sample = head.filter_map { |line| Jsonl.parse(line.strip)[:text] unless line.strip.empty? }
        segmenter.fit(Segmenter.runs(sample.join("\n")), rounds: options.fetch(:rounds, 2).to_i)
      end
    end
  end
end
