# frozen_string_literal: true

RSpec.describe TWPipeline::Sorting do
  before { TWPipeline.resources = TWPipeline::Resources.detect(cores: 2, memory: "64M") }

  describe ".tally" do
    it "ranks by count then key and applies the floor" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "counts.tsv")
        result = described_class.tally(path, floor: 2) do |push|
          %w[乙 甲 甲 丙 乙 甲].each { |key| push.call(key) }
        end

        expect(result.fetch(:keys_written)).to(eq(6))
        expect(result.fetch(:rows)).to(eq(2))
        expect(File.readlines(path).map { |line| line.chomp.split("\t") }).to(eq([%w[3 甲], %w[2 乙]]))
      end
    end

    it "preserves keys containing spaces" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "counts.tsv")
        described_class.tally(path) { |push| 2.times { push.call("提供 相關 細節") } }

        expect(File.readlines(path).map { |line| line.chomp.split("\t") }).to(eq([["2", "提供 相關 細節"]]))
      end
    end
  end

  describe ".sort" do
    it "carries the declared budget in the flags" do
      command = described_class.sort

      expect(command).to(include("-S 51M"))
      expect(command).to(include("--parallel 2"))
    end
  end
end
