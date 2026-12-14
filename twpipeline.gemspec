# frozen_string_literal: true

require_relative "lib/twpipeline/version"

Gem::Specification.new do |spec|
  spec.name = "twpipeline"
  spec.version = TWPipeline::VERSION
  spec.authors = ["Den Patin 丁丹旭"]
  spec.email = "hi@dpat.in"

  spec.summary = "Taiwanese Mandarin corpus pipeline: web crawl to n-gram tables counted once per operator"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    Eleven JSONL stages from the HPLT 3.0 web crawl to n-gram tables of Taiwanese Mandarin: gating
    by Taiwanese domain and platform with one unit per site or blog, web-register rules, punctuation
    normalization, sentence segmentation, character and vocabulary checks through twfilter,
    block-level Taiwan evidence restricted to terms that OpenCC s2twp does not introduce, summed
    sentence by sentence, deduplication per unit and sentence, Viterbi word segmentation, unit
    screening for content farms, converted text, gibberish and spam, grouping of units that share
    sentences into operators, and n-gram counting once per operator by external sort. Worker count
    and buffer sizes follow the declared cores and memory.
  DESCRIPTION

  spec.homepage = "https://github.com/taiwan-corpora/twpipeline"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.4"

  spec.files = Dir["lib/**/*.rb"] + Dir["sig/**/*.rbs"] + Dir["bin/*"] + Dir["data/**/*"] +
    %w[tools/build_vocabulary.py tools/rebuild.sh README.md CHANGELOG.md LICENSE CITATION.cff]
  spec.bindir = "bin"
  spec.executables = ["twpipeline"]
  spec.require_paths = ["lib"]

  spec.add_dependency "fiddle", "~> 1.1"
  spec.add_dependency "json", ">= 2.17", "< 4"
  spec.add_dependency "public_suffix", "~> 7.1"
  spec.add_dependency "twfilter", "~> 1.0"

  spec.add_development_dependency "rake", "~> 13.4"
  spec.add_development_dependency "rbs", "~> 4.1"
  spec.add_development_dependency "rspec", "~> 3.13"

  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "documentation_uri" => "https://huggingface.co/datasets/taiwan-corpora/twngrams",
    "rubygems_mfa_required" => "true"
  }
end
