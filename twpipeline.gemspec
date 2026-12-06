# frozen_string_literal: true

require_relative "lib/twpipeline/version"

Gem::Specification.new do |spec|
  spec.name = "twpipeline"
  spec.version = TWPipeline::VERSION
  spec.authors = ["Den Patin 丁丹旭"]
  spec.email = "hi@dpat.in"

  spec.summary = "Corpus construction pipeline for Taiwanese Mandarin"
  spec.description = <<~DESCRIPTION.tr("\n", " ").strip
    Nine JSONL stages from an HPLT web crawl to n-gram count tables: source gating,
    Taiwan-standard punctuation normalization, sentence segmentation, character-inventory and
    lexical-origin filtering through twfilter, block-level evidence judgment, exact sentence
    deduplication, Viterbi word segmentation and external-sort counting. Worker count and
    buffer sizes follow the declared cores and memory.
  DESCRIPTION

  spec.homepage = "https://github.com/taiwan-corpora/twpipeline"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.4"

  spec.files = Dir["lib/**/*.rb"] + Dir["sig/**/*.rbs"] + Dir["bin/*"] + Dir["data/**/*"] +
    %w[README.md CHANGELOG.md LICENSE]
  spec.bindir = "bin"
  spec.executables = ["twpipeline"]
  spec.require_paths = ["lib"]

  spec.add_dependency "fiddle", "~> 1.1"
  spec.add_dependency "twfilter", "~> 0.2"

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
