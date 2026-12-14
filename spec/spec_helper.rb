# frozen_string_literal: true

require "json"
require "stringio"
require "tmpdir"

require_relative "../lib/twpipeline"
require_relative "support/pipeline"
require_relative "support/crawl"
require_relative "support/recount"

RSpec.configure do |config|
  config.expect_with(:rspec) do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
    expectations.syntax = :expect
  end

  config.mock_with(:rspec) do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.include(Pipeline)

  config.before(:suite) { TWPipeline.warm_up }
  config.before { TWPipeline.resources = TWPipeline::Resources.detect(cores: 1, memory: "256M") }
  config.after { TWPipeline.resources = nil }

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand(config.seed)
end
