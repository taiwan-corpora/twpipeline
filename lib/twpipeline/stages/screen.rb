# frozen_string_literal: true

require "zlib"

module TWPipeline
  module Stages
    class Screen < Stage
      register("09_screen", 9)

      THRESHOLDS = {
        shingle_spread: 200,
        farm_hits: 3,
        artefact_sentences: 200,
        artefact_hits: 3,
        artefact_rate: 20,
        small_artefact_sentences: 10,
        small_artefact_hits: 2,
        gibberish_share: 0.9,
        gibberish_tokens: 10,
        gibberish_unit_sentences: 3,
        gibberish_unit_share: 0.1,
        spam_unit_sentences: 3,
        spam_unit_share: 0.05
      }.freeze

      SHINGLE = 12
      ALL_DIGIT = /\A[0-9]+\.tw\z/
      UNIT_RULES = %i[all_digit blocklist artefact small_artefact farm_account gibberish_unit spam_unit].freeze

      Statistics = Data.define(:unit, :kind, :sentences, :artefacts, :passed, :widespread, :gibberish, :spam)
      Signals = Data.define(:hot, :gibberish, :spam)

      class << self
        def drops? = true

        def shingles(text)
          Segmenter.runs(text).each_with_object(Set.new) do |run, hashes|
            (0..(run.length - SHINGLE)).each do |start|
              bytes = run[start, SHINGLE]
              hashes << ((Zlib.crc32(bytes) << 32) | Zlib.adler32(bytes))
            end
          end
        end
      end

      def call(input, output)
        rewound(input) do |reread|
          @hot = spread(reread)
          counts = Hash.new(0)
          reread.call do |io|
            each_group_batch(io) do |batch|
              Parallel
                .map(batch, workers: resources.cores, weight: GROUP_BYTES) { |lines| judge(lines) }
                .each do |statistics, verdict, rows, tally|
                  units.puts(statistics.to_h.values.push(verdict || "kept").join("\t"))
                  counts[:units] += 1
                  counts[:"units_#{verdict || "kept"}"] += 1
                  tally.each { |key, value| counts[key] += value }
                  rows.each { |row| output.puts(row) }
                end
            end
          end

          units.close
          counts.merge(hot_shingles: @hot.size)
        end
      end

      private

      def blocklist = @blocklist ||= list("blocklist.txt").to_set

      def artefacts = @artefacts ||= Regexp.union(list("artefacts.txt"))

      def spam_lexicon = @spam_lexicon ||= Regexp.union(list("spam_lexicon.txt"))

      def boilerplate = @boilerplate ||= TWPipeline
        .data("boilerplate.txt")
        .each_line(chomp: true)
        .reject(&:empty?)
        .to_set

      def list(name) = TWPipeline.data(name).read.split

      def units
        @units ||= Pathname(options.fetch(:out, TWPipeline.work)).tap(&:mkpath).join("units.tsv").open("w").tap do |io|
          io.puts([*Statistics.members, :verdict].join("\t"))
        end
      end

      def spread(reread)
        table = TWPipeline.work.join("tmp", "shingles.#{Process.pid}.tsv")
        Sorting.tally(table, floor: threshold(:shingle_spread), resources: resources) do |push|
          reread.call do |io|
            each_group_batch(io) do |batch|
              Parallel
                .map(batch, workers: resources.cores, weight: GROUP_BYTES) { |lines| unit_shingles(lines) }
                .each { |hashes| push.call(hashes) unless hashes.empty? }
            end
          end
        end

        table.each_line.to_set { |line| line.split("\t", 2).last.to_i(16) }
      ensure
        table&.delete if table&.exist?
      end

      def unit_shingles(lines)
        lines
          .each_with_object(Set.new) do |line, hashes|
            record = Jsonl.parse(line)
            hashes.merge(self.class.shingles(record[:text])) unless record[:ok] == false
          end
          .map { |hash| hash.to_s(16) }
          .join("\n")
      end

      def judge(lines)
        records = lines.map { |line| Jsonl.parse(line) }
        signals = records.map { |record| signals_of(record) }
        passed = signals.compact
        statistics = Statistics.new(
          unit: records.first.fetch(:unit),
          kind: records.first.fetch(:kind),
          sentences: records.length,
          artefacts: records.count { |record| artefacts.match?(record[:text]) },
          passed: passed.length,
          widespread: passed.count(&:hot),
          gibberish: passed.count(&:gibberish),
          spam: passed.count(&:spam)
        )
        verdict = UNIT_RULES.find { |rule| unit_rule?(rule, statistics) }
        tally = Hash.new(0)
        rows = records.zip(signals).filter_map do |record, signal|
          next (drop? ? nil : Jsonl.dump(record)) if signal.nil?

          rule = sentence_rule(record, verdict, signal)
          tally[rule || :kept] += 1
          tally[:"#{rule || :kept}_han"] += Segmenter.runs(record[:text]).sum(&:length)
          next if rule && drop?

          Jsonl.dump(rule ? flag(record, [TWFilter::Finding.new(check: :screen, code: rule)]) : record)
        end

        [statistics, verdict, rows, tally]
      end

      def signals_of(record)
        return nil if record[:ok] == false

        Signals.new(
          hot: hot?(record[:text]),
          gibberish: gibberish?(record),
          spam: spam_lexicon.match?(record[:text])
        )
      end

      def sentence_rule(record, verdict, signal)
        return :withheld if record[:withheld]
        return verdict if verdict
        return :gibberish if signal.gibberish
        return :spam_lexicon if signal.spam
        return :boilerplate if boilerplate.include?(record[:text])

        :shingle_spread if signal.hot
      end

      def unit_rule?(rule, statistics)
        sentences = statistics.sentences
        artefacts = statistics.artefacts

        case rule
        in :all_digit
          statistics.kind == "domain" && statistics.unit.match?(ALL_DIGIT)
        in :blocklist
          blocklist.include?(statistics.unit)
        in :artefact
          sentences >= threshold(:artefact_sentences) &&
            artefacts >= threshold(:artefact_hits) &&
            artefacts *
            10_000 >= threshold(:artefact_rate) *
            sentences
        in :small_artefact
          sentences >= threshold(:small_artefact_sentences) &&
            sentences < threshold(:artefact_sentences) &&
            artefacts >= threshold(:small_artefact_hits)
        in :farm_account
          statistics.kind == "account" && statistics.widespread >= threshold(:farm_hits)
        in :gibberish_unit
          statistics.gibberish >= threshold(:gibberish_unit_sentences) &&
            statistics.gibberish >= share(:gibberish_unit_share) *
            statistics.passed
        in :spam_unit
          statistics.spam >= threshold(:spam_unit_sentences) &&
            statistics.spam >= share(:spam_unit_share) *
            statistics.passed
        end
      end

      def hot?(text) = self.class.shingles(text).any? { |hash| @hot.include?(hash) }

      def gibberish?(record)
        tokens = record.fetch(:tokens) { raise Error, "09_screen needs the tokens of 08_tokenize" }.flatten
        tokens.length >= threshold(:gibberish_tokens) &&
          tokens.count { |token| token.length == 1 } >= share(:gibberish_share) *
          tokens.length
      end
    end
  end
end
