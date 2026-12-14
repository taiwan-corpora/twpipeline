# frozen_string_literal: true

RSpec.describe TWPipeline::Parallel do
  describe ".map" do
    it "keeps input order across forked workers" do
      expect(described_class.map(1..9, workers: 3) { |n| n * n }).to(eq([1, 4, 9, 16, 25, 36, 49, 64, 81]))
    end

    it "raises with the worker's message when a worker fails" do
      expect { described_class.map(%w[{} {broken], workers: 2) { |line| TWPipeline::Jsonl.parse(line) } }
        .to(raise_error(TWPipeline::Error, /malformed JSONL/))
    end

    it "raises when a worker dies without a result" do
      expect { described_class.map([1, 2], workers: 2) { |n| n == 2 ? Process.kill(:KILL, Process.pid) : n } }
        .to(raise_error(TWPipeline::Error, /worker \d+ failed/))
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

  describe ".result" do
    it "reads a missing or truncated payload as a failure" do
      expect(described_class.result("")).to(eq([:error, "no result"]))
      expect(described_class.result(Marshal.dump([:ok, "long value"])[0, 6])).to(eq([:error, "truncated result"]))
    end
  end

  describe ".fold" do
    it "folds the whole list in one call on one worker and per slice on several" do
      expect(described_class.fold([1, 2, 3], workers: 1, &:sum)).to(eq([6]))
      expect(described_class.fold([1, 2, 3, 4], workers: 2, &:sum)).to(eq([3, 7]))
    end
  end
end
