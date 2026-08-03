# frozen_string_literal: true

RSpec.describe TWPipeline::Stages::Count do
  let(:template) { %w[提供 相關 細節] }

  def trigram(directory)
    File.readlines(File.join(directory, "token_3gram.tsv")).map { |line| line.chomp.split("\t") }
  end

  it "counts occurrences by default" do
    Dir.mktmpdir do |directory|
      records = Array.new(4) { |index| {id: "d#{index}", host: "spam.tw", tokens: template} }
      capture(described_class.new(out: directory, orders: [3], floor: 1), jsonl(*records))

      expect(trigram(directory)).to(eq([["4", template.join(" ")]]))
    end
  end

  it "counts independent sites, not republications, under --once-per host" do
    Dir.mktmpdir do |directory|
      records = [
        {id: "a", host: "spam.tw", tokens: template},
        {id: "b", host: "spam.tw", tokens: template},
        {id: "c", host: "spam.tw", tokens: template},
        {id: "d", host: "real.tw", tokens: template}
      ]
      capture(described_class.new(out: directory, orders: [3], floor: 1, once_per: "host"), jsonl(*records))

      expect(trigram(directory)).to(eq([["2", template.join(" ")]]))
    end
  end

  it "still honors the floor under --once-per host" do
    Dir.mktmpdir do |directory|
      records = [
        {id: "a", host: "one.tw", tokens: template},
        {id: "b", host: "two.tw", tokens: template},
        {id: "c", host: "one.tw", tokens: %w[今天 天氣 很好]}
      ]
      capture(described_class.new(out: directory, orders: [3], floor: 2, once_per: "host"), jsonl(*records))

      expect(trigram(directory)).to(eq([["2", template.join(" ")]]))
    end
  end

  it "falls back to the document when the grouping field is absent" do
    Dir.mktmpdir do |directory|
      records = Array.new(3) { |index| {id: "d#{index}", tokens: template} }
      capture(described_class.new(out: directory, orders: [3], floor: 1, once_per: "host"), jsonl(*records))

      expect(trigram(directory)).to(eq([["3", template.join(" ")]]))
    end
  end
end
