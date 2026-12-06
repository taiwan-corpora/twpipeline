# frozen_string_literal: true

RSpec.describe TWPipeline::Parallel do
  describe ".map" do
    it "keeps input order across forked workers" do
      expect(described_class.map(1..9, workers: 3) { |n| n * n }).to(eq([1, 4, 9, 16, 25, 36, 49, 64, 81]))
    end
  end

  describe ".pipe" do
    it "writes every result line in input order and counts both sides" do
      output = StringIO.new
      counts = described_class.pipe(StringIO.new("a\nb\nc\n"), output, workers: 2, budget: 2) { |line|
        [line.strip, line.strip.upcase]
      }

      expect(output.string.split).to(eq(%w[a A b B c C]))
      expect(counts).to(eq(read: 3, written: 6))
    end
  end
end
