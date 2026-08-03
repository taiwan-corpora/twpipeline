# frozen_string_literal: true

module TWPipeline
  module Stages
    class Script < MapStage
      register("04_script", 4)

      def transform(record)
        subject = TWFilter::Subject.new(record.fetch(:text, ""), policy: policy)
        flag(record.merge(tier: TWFilter::Checks::Script.tier_of(subject.text)), TWFilter::Checks::Script.call(subject))
      end
    end
  end
end
