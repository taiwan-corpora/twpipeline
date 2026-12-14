# frozen_string_literal: true

RSpec.describe TWPipeline::Segmenter do
  def segmenter(words)
    described_class.new(words: words.to_set).tap do |instance|
      instance.fit(described_class.runs(words.join), rounds: 1)
    end
  end

  describe ".runs" do
    it "extracts han runs and drops everything else" do
      expect(described_class.runs("台北 101 → 車站!")).to(eq(%w[台北 車站]))
    end

    it "takes the Han characters twfilter takes: 〇, every CJK extension and the compatibility ideographs" do
      text = "民國一〇五年，㐀𠀀𪜀𫝀𫠠𬺰𰀀𱍐，﨑頂、丽"

      expect(described_class.runs(text)).to(eq(%w[民國一〇五年 㐀𠀀𪜀𫝀𫠠𬺰𰀀𱍐 﨑頂 丽]))
      expect(text.scan(described_class::HAN_RUN)).to(eq(TWFilter::Han.runs(text)))
    end
  end

  describe "#call" do
    it "prefers dictionary words over characters" do
      expect(segmenter(%w[台北 車站]).call("台北車站")).to(eq(%w[台北 車站]))
    end

    it "falls back to singletons on unknown characters" do
      expect(segmenter(%w[台北]).call("台北貓")).to(eq(%w[台北 貓]))
    end
  end

  describe "#fit" do
    it "settles an ambiguous split by EM re-estimation" do
      words = %w[明天 天氣 明 天氣]
      instance = described_class.new(words: words.to_set)
      instance.fit(Array.new(20, "明天天氣"), rounds: 2)

      expect(instance.call("明天天氣")).to(eq(%w[明天 天氣]))
    end
  end

  describe ".load" do
    it "accepts word lists and frequency hashes" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "vocabulary.json")
        File.write(path, JSON.generate(words: {"台北" => 9}, chars: %w[台 北]))

        expect(described_class.load(path).fit(["台北"], rounds: 1).call("台北")).to(eq(%w[台北]))
      end
    end
  end
end
