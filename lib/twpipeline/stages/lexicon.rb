# frozen_string_literal: true

module TWPipeline
  module Stages
    class Lexicon < MapStage
      register("05_lexicon", 5)

      CHECKS = [TWFilter::Checks::Lexicon, TWFilter::Checks::Erhua, TWFilter::Checks::Wenyan].freeze

      def transform(record)
        subject = TWFilter::Subject.new(record.fetch(:text, ""), policy: policy)
        flag(record, CHECKS.flat_map { |check| check.call(subject) })
      end
    end
  end
end
