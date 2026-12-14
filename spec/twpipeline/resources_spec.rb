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
    it "stays below the declared budget, in whole kibibytes" do
      expect(described_class.detect(cores: 1, memory: "1.9G").sort_buffer).to(eq("1593835K"))
      expect(described_class.detect(cores: 1, memory: "10G").sort_buffer(2)).to(eq("4194304K"))
    end
  end

  describe "defaults" do
    around do |example|
      saved = ENV.values_at("TWP_CORES", "TWP_MEMORY")
      ENV.delete("TWP_CORES")
      ENV.delete("TWP_MEMORY")
      example.run
    ensure
      ENV["TWP_CORES"], ENV["TWP_MEMORY"] = saved
    end

    it "takes every core and half the physical memory when nothing is declared" do
      resources = described_class.detect

      expect(resources.cores).to(eq(Etc.nprocessors))
      expect(resources.memory_bytes).to(eq((described_class.total_memory * 0.5).to_i))
      expect(described_class.total_memory).to(be > 1024 ** 3)
    end

    it "accepts a byte count as an integer" do
      expect(described_class.parse(4096)).to(eq(4096))
    end

    it "asks for cores and memory and keeps the suggestion on an empty answer" do
      prompts = StringIO.new
      answered = described_class.ask(io: prompts, input: StringIO.new("3\n2G\n"))
      kept = described_class.ask(io: StringIO.new, input: StringIO.new("\n\n"))

      expect([answered.cores, answered.memory]).to(eq([3, "2G"]))
      expect(kept).to(eq(described_class.detect))
      expect(prompts.string).to(include("cores [", "usable memory ["))
    end
  end
end
