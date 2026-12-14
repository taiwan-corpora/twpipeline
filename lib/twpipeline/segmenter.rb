# frozen_string_literal: true

require "digest"
require "json"

module TWPipeline
  class Segmenter
    MAX_WORD = 8
    HAN_RUN = TWFilter::Han::RUN

    Model = Data.define(:cost, :char_cost, :unseen_word, :unseen_char, :max_word)

    class << self
      def load(path) = new(words: entries(JSON.parse(Pathname(path).read).fetch("words")))

      def restore(path)
        data = JSON.parse(Pathname(path).read)
        model = Model.new(**Model.members.to_h { |member| [member, data.fetch(member.to_s)] })
        new(words: entries(data.fetch("words")), model: model)
      end

      def entries(value) = (value.is_a?(Hash) ? value.keys : Array(value)).to_set

      def runs(text) = text.scan(HAN_RUN)
    end

    attr_reader :words, :model

    def initialize(words:, model: nil)
      @words = words
      @limit = [words.map(&:length).max.to_i, MAX_WORD].min
      @model = model
    end

    def digest = Digest::SHA256.hexdigest(words.sort.join("\n"))

    def save(path)
      fitted = model.to_h.merge(cost: model.cost.sort.to_h, char_cost: model.char_cost.sort.to_h)
      Pathname(path).write(JSON.generate({words: words.sort}.merge(fitted)))
    end

    def fit(runs, rounds: 2)
      counts = naive_counts(runs)
      rounds.times do
        @model = build_model(*counts)
        counts = recount(runs)
      end

      @model = build_model(*counts)
      self
    end

    def call(text) = self.class.runs(text).flat_map { |run| segment(run) }

    def segment(run)
      chars = run.chars
      size = chars.length
      best = Array.new(size + 1, Float::INFINITY)
      best[0] = 0.0
      back = Array.new(size + 1, 0)

      (1..size).each do |stop|
        ([1, stop - @model.max_word + 1].max..stop).each do |start|
          previous = best[start - 1]
          next if previous.infinite?

          token = chars[(start - 1)...stop].join
          price = price_of(token)
          next if price.nil?

          value = previous + price
          next unless value < best[stop]

          best[stop] = value
          back[stop] = start - 1
        end
      end

      unwind(chars, back, size)
    end

    private

    def price_of(token)
      return @model.char_cost.fetch(token, @model.unseen_char) if token.length == 1
      return @model.cost.fetch(token, @model.unseen_word) if @words.include?(token)

      nil
    end

    def unwind(chars, back, size)
      pieces = []
      stop = size
      while stop.positive?
        start = back[stop]
        pieces << chars[start...stop].join
        stop = start
      end

      pieces.reverse
    end

    def naive_counts(runs)
      word_counts = Hash.new(0)
      char_counts = Hash.new(0)

      runs.each do |run|
        chars = run.chars
        chars.each { |char| char_counts[char] += 1 }
        chars.length.times do |start|
          (2..[@limit, chars.length - start].min).each do |length|
            token = chars[start, length].join
            word_counts[token] += 1 if @words.include?(token)
          end
        end
      end

      [word_counts, char_counts]
    end

    def recount(runs)
      word_counts = Hash.new(0)
      char_counts = Hash.new(0)

      runs.each do |run|
        segment(run).each { |token| (token.length == 1 ? char_counts : word_counts)[token] += 1 }
      end

      [word_counts, char_counts]
    end

    def build_model(word_counts, char_counts)
      total = [word_counts.each_value.sum + char_counts.each_value.sum, 1].max

      Model.new(
        cost: word_counts.transform_values { |count| -Math.log(count.fdiv(total)) },
        char_cost: char_counts.transform_values { |count| -Math.log(count.fdiv(total)) },
        unseen_word: -Math.log(0.5 / total),
        unseen_char: -Math.log(0.2 / total),
        max_word: @limit
      )
    end
  end
end
