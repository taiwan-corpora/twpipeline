# frozen_string_literal: true

require "zlib"

module TWPipeline
  module Stages
    class Tokenize < MapStage
      register("08_tokenize", 8)

      VOCABULARY_SHA256 = "52a0eed00e2d230606080d53cc94f039160c09367ace2e93a32b136f611b3621"
      FIT_SALT = "fit|"
      FIT_MODULUS = 22
      FIT_ROUNDS = 2

      def call(input, output)
        rewound(input) do |reread|
          verify(segmenter)
          sample = options[:model] ? 0 : fit(reread)
          counts = reread.call { |io| Parallel.pipe(io, output, workers: resources.cores) { |line| process(line) } }
          counts.merge(fit_sentences: sample, vocabulary_sha256: segmenter.digest)
        end
      end

      def transform(record)
        return record if record[:ok] == false

        record.merge(tokens: Segmenter.runs(record.fetch(:text)).map { |run| segmenter.segment(run) })
      end

      private

      def live?(record) = record[:ok] != false && !record[:withheld]

      def segmenter
        @segmenter ||= options[:model] ? Segmenter.restore(options[:model]) : Segmenter.load(vocabulary)
      end

      def vocabulary
        options[:vocabulary] ||
          ENV["TWP_VOCABULARY"] ||
          raise(Error, "--vocabulary or --model is required")
      end

      def verify(segmenter)
        expected = options.fetch(:vocabulary_sha256, VOCABULARY_SHA256)
        return if segmenter.digest == expected

        raise(
          Error,
          "vocabulary SHA-256 is #{segmenter.digest}, expected #{expected} " \
            "(pass --vocabulary-sha256 to use another vocabulary)"
        )
      end

      def fit(reread)
        sample = []
        reread.call do |io|
          Parallel.batches(io.each_line) do |lines|
            texts = Parallel.map(lines, workers: resources.cores) do |line|
              record = Jsonl.parse(line)
              record[:text] if live?(record) && sampled?(record[:text])
            end

            sample.concat(texts.compact)
          end
        end

        segmenter.fit(Segmenter.runs(sample.join("\n")), rounds: FIT_ROUNDS)
        segmenter.save(directory.join("model.json"))
        sample.length
      end

      def sampled?(text) = (Zlib.crc32(FIT_SALT + text) % FIT_MODULUS).zero?

      def directory = Pathname(options.fetch(:out, TWPipeline.work)).tap(&:mkpath)
    end
  end
end
