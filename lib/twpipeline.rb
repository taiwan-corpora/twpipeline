# frozen_string_literal: true

require "English"
require "digest"
require "pathname"
require "set"
require "tempfile"
require "twfilter"

require_relative "twpipeline/version"
require_relative "twpipeline/resources"
require_relative "twpipeline/parallel"
require_relative "twpipeline/rusage"
require_relative "twpipeline/bench"
require_relative "twpipeline/jsonl"
require_relative "twpipeline/sorting"
require_relative "twpipeline/frequency"
require_relative "twpipeline/segmenter"
require_relative "twpipeline/stage"
require_relative "twpipeline/sources/hplt"
require_relative "twpipeline/stages/ingest"
require_relative "twpipeline/stages/normalize"
require_relative "twpipeline/stages/segment"
require_relative "twpipeline/stages/script"
require_relative "twpipeline/stages/lexicon"
require_relative "twpipeline/stages/evidence"
require_relative "twpipeline/stages/dedup"
require_relative "twpipeline/stages/tokenize"
require_relative "twpipeline/stages/screen"
require_relative "twpipeline/stages/operators"
require_relative "twpipeline/stages/count"

module TWPipeline
  class Error < StandardError
  end

  ROOT = Pathname(__dir__).parent

  class << self
    attr_writer :resources

    def resources = @resources ||= Resources.detect

    def work = Pathname(ENV.fetch("TWP_WORK", ROOT.parent.join("work").to_s))

    def data(*parts) = ROOT.join("data", *parts)

    def provenance(
      vocabulary: nil,
      model: nil,
      preset: "corpus",
      policy: TWFilter::Policy.public_send(preset),
      settings: self.settings()
    )
      code = Digest::SHA256.new
      ROOT.glob("lib/**/*.rb").sort.each { |path| code << path.relative_path_from(ROOT).to_s << path.read }

      {
        twpipeline: VERSION,
        code_sha256: code.hexdigest,
        lists: ROOT.glob("data/*.txt").sort.to_h { |path| [path.basename.to_s, Digest::SHA256.file(path).hexdigest] },
        twfilter: TWFilter.provenance,
        policy: {preset: preset, **recorded(policy)},
        settings: settings,
        vocabulary: vocabulary &&
          {
            path: vocabulary.to_s,
            sha256: Digest::SHA256.file(vocabulary).hexdigest,
            words_sha256: Segmenter.load(vocabulary).digest
          },
        model: model && {path: model.to_s, sha256: Digest::SHA256.file(model).hexdigest}
      }.compact
    end

    def settings(
      block: TWFilter::Block::SIZE,
      group: Stages::Evidence::GROUP,
      thresholds: {},
      orders: Stages::Count::DEFAULT_ORDERS,
      floor: Stages::Count::DEFAULT_FLOOR,
      unit: Stages::Count::DEFAULT_UNIT,
      once_per: Stages::Count::DEFAULT_ONCE_PER
    )
      {
        block: block.to_i,
        group: group,
        thresholds: Stage.thresholds.merge(thresholds),
        count: {orders: Stages::Count.orders_of(orders), floor: floor.to_i, unit: unit, once_per: once_per}
      }
    end

    def warm_up
      TWFilter::Checks::Script.tiers
      TWFilter::Checks::Lexicon.hard_terms
      TWFilter::Checks::Lexicon.soft_terms
      TWFilter::Checks::Lexicon.exceptions
      TWFilter::Checks::Lexicon.regional_terms
      TWFilter::Checks::Lexicon.foreign_topics
      TWFilter::Checks::Lexicon.cantonese_chars
      TWFilter::Checks::Erhua.headed
      TWFilter::Checks::Erhua.offender("兒")
      TWFilter::Checks::Wenyan.markers
      TWFilter::Evidence.terms
      self
    end

    private

    def recorded(policy)
      policy
        .to_h
        .merge(evidence_dominance: TWFilter::Evidence.threshold(policy.evidence_dominance))
        .transform_values do |value|
          value.is_a?(Range) ? [value.begin, value.end.infinite? ? nil : value.end] : value
        end
    end
  end
end
