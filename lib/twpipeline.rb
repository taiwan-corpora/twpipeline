# frozen_string_literal: true

require "English"
require "pathname"
require "set"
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
  end
end
