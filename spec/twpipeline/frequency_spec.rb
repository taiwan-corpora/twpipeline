# frozen_string_literal: true

RSpec.describe TWPipeline::Frequency do
  let(:sizes) { {"a" => 500, "b" => 500} }

  describe ".dispersion" do
    it "is zero when use matches the part sizes" do
      expect(described_class.dispersion({"a" => 10, "b" => 10}, sizes)).to(be_within(1e-9).of(0.0))
    end

    it "is maximal when use is confined to one part" do
      expect(described_class.dispersion({"a" => 20}, sizes)).to(be_within(1e-9).of(0.5))
    end

    it "is zero for an absent key" do
      expect(described_class.dispersion({}, sizes)).to(be_within(1e-9).of(0.0))
    end
  end

  describe ".table" do
    it "aggregates parts and adjusts by dispersion" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "counts.tsv")
        File.write(
          path,
          <<~TSV
            3\t甲\ta
            1\t甲\tb
            4\t乙\ta
          TSV
        )

        rows = described_class.table(path, sizes)
        even, skewed = rows.partition { |row| row[:key] == "甲" }.map(&:first)

        expect(even).to(include(frequency: 4, parts: 2))
        expect(skewed[:dispersion]).to(be > even[:dispersion])
        expect(skewed[:adjusted]).to(be < skewed[:frequency])
      end
    end
  end

  describe ".each_key" do
    it "yields nothing for an empty file" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "empty.tsv")
        File.write(path, "")

        expect(described_class.each_key(path).to_a).to(be_empty)
      end
    end
  end
end
