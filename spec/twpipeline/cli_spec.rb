# frozen_string_literal: true

require "twpipeline/cli"

RSpec.describe TWPipeline::CLI do
  def settings_for(*argv)
    cli = described_class.new(argv)
    cli.send(:parser).parse!(argv.dup, into: parsed = {})
    cli.instance_variable_set(:@options, parsed.transform_keys { |key| key.to_s.tr("-", "_").to_sym })
    cli.send(:settings)
  end

  it "forwards hyphenated options to the stage" do
    settings = settings_for("--once-per", "host", "--host-cap", "5", "09_count")

    expect(settings[:once_per]).to(eq("host"))
    expect(settings[:host_cap]).to(eq(5))
  end

  it "forwards plain options through the key normalization" do
    settings = settings_for("--floor", "40", "--unit", "char", "09_count")

    expect(settings[:floor]).to(eq(40))
    expect(settings[:unit]).to(eq("char"))
  end

  it "declares no option that is neither forwarded nor deliberately local" do
    local = %i[cores memory ask policy drop from to quiet]
    declared = described_class
      .new([])
      .send(:parser)
      .top
      .list
      .grep(OptionParser::Switch)
      .filter_map { |switch| switch.long.first&.delete_prefix("--")&.tr("-", "_")&.to_sym }
    forwarded = described_class.new([]).send(:settings).keys |
      %i[source input residue allowlist vocabulary out orders unit floor parts once_per block group ubiquity host_cap]

    expect(declared - forwarded - local).to(be_empty)
  end
end
