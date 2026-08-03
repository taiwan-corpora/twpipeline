# frozen_string_literal: true

module TWPipeline
  module Stages
    class Normalize < MapStage
      register("02_normalize", 2)

      def transform(record)
        original = record.fetch(:text, "")
        normalized = TWFilter.normalize(original, collapse_repeats: options.fetch(:collapse_repeats, true))
        record.merge(text: normalized, normalized: normalized != original)
      end
    end
  end
end
