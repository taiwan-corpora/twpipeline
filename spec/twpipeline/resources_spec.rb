# frozen_string_literal: true

RSpec.describe TWPipeline::Resources do
  describe ".parse" do
    it "parses every suffix" do
      expect(described_class.parse("8G")).to(eq(8 * (1024 ** 3)))
      expect(described_class.parse("512M")).to(eq(512 * (1024 ** 2)))
      expect(described_class.parse("1.5K")).to(eq(1536))
      expect(described_class.parse("4096")).to(eq(4096))
      expect(described_class.parse(nil)).to(be_nil)
      expect(described_class.parse("")).to(be_nil)
    end

    it "rejects nonsense" do
      expect { described_class.parse("plenty") }.to(raise_error(TWPipeline::Error))
    end
  end

  describe ".detect" do
    it "prefers explicit arguments over the environment" do
      resources = described_class.detect(cores: 4, memory: "2G")

      expect(resources.cores).to(eq(4))
      expect(resources.memory_bytes).to(eq(2 * (1024 ** 3)))
      expect(resources.memory).to(eq("2G"))
    end

    it "never returns zero cores" do
      expect(described_class.detect(cores: 0, memory: "1G").cores).to(eq(1))
    end
  end

  describe "#sort_buffer" do
    it "stays below the declared budget" do
      expect(described_class.detect(cores: 1, memory: "10G").sort_buffer).to(eq("8G"))
    end
  end
end
