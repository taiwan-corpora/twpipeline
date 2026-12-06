# frozen_string_literal: true

RSpec.describe TWPipeline::Stages do
  describe "02_normalize" do
    it "rewrites punctuation and records that it did" do
      rows, = capture(TWPipeline::Stages::Normalize.new, jsonl(document("他說“好”...")))

      expect(rows.first.fetch(:text)).to(eq("他說「好」……"))
      expect(rows.first.fetch(:normalized)).to(be(true))
    end
  end

  describe "03_segment" do
    it "projects the document into sentences and keeps provenance" do
      rows, counts = capture(
        TWPipeline::Stages::Segment.new,
        jsonl(document("今天天氣很好我們去散步。明天再說吧。"))
      )

      expect(counts).to(include(documents: 1, sentences: 2))
      expect(rows.map { |row| row.fetch(:id) }).to(eq(%w[d1#0 d1#1]))
      expect(rows.map { |row| row.fetch(:doc) }).to(eq(%w[d1 d1]))
      expect(rows.first.fetch(:host)).to(eq("example.tw"))
      expect(rows.first).not_to(have_key(:normalized))
    end
  end

  describe "04_script" do
    it "flags without dropping by default" do
      rows, = capture(TWPipeline::Stages::Script.new, jsonl(document("这个政策有没有经过评估")))

      expect(rows.first.fetch(:ok)).to(be(false))
      expect(codes(rows.first)).to(include("simplified"))
    end

    it "removes rejected records under --drop" do
      rows, = capture(TWPipeline::Stages::Script.new(drop: true), jsonl(document("这个政策")))

      expect(rows).to(be_empty)
    end
  end

  describe "05_lexicon" do
    it "marks soft markers under the corpus policy" do
      rows, = capture(TWPipeline::Stages::Lexicon.new, jsonl(document("這個程式的運行狀況非常穩定良好")))

      expect(rows.first.fetch(:ok)).to(be(true))
      expect(codes(rows.first)).to(include("mainland_soft"))
    end
  end

  describe "06_evidence" do
    it "rejects a block without Taiwan evidence" do
      plain = Array.new(4) { |index| document("今天天氣很好我們出去走走", id: "d#{index}", doc: "d1") }
      rows, counts = capture(TWPipeline::Stages::Evidence.new, jsonl(*plain))

      expect(counts.fetch(:dropped)).to(eq(4))
      expect(codes(rows.first)).to(include("no_taiwan_evidence"))
    end

    it "keeps a block carrying Taiwan markers" do
      marked = Array.new(4) { |index|
        document("行政院昨天公布了新的政策方向", id: "d#{index}", doc: "d1")
      }
      _, counts = capture(TWPipeline::Stages::Evidence.new, jsonl(*marked))

      expect(counts.fetch(:kept)).to(eq(4))
    end

    it "judges documents as separate blocks" do
      records = [
        document("行政院昨天公布了新的政策方向", id: "a0", doc: "a"),
        document("今天天氣很好我們出去走走", id: "b0", doc: "b")
      ]
      rows, counts = capture(TWPipeline::Stages::Evidence.new, jsonl(*records))

      expect(counts.fetch(:blocks)).to(eq(2))
      expect(rows.map { |row| row.fetch(:ok) }).to(eq([true, false]))
    end
  end

  describe "07_dedup" do
    it "keeps the first occurrence of each type" do
      repeated = Array.new(3) { |index|
        document("提供相關細節的諮詢服務", id: "d#{index}", host: "spam#{index}.tw")
      }
      rows, counts = capture(TWPipeline::Stages::Dedup.new(drop: true), jsonl(*repeated))

      expect(rows.length).to(eq(1))
      expect(counts).to(include(duplicates: 2, types: 1))
    end

    it "flags later copies as duplicates without --drop" do
      repeated = Array.new(2) { |index| document("提供相關細節的諮詢服務", id: "d#{index}") }
      rows, = capture(TWPipeline::Stages::Dedup.new, jsonl(*repeated))

      expect(rows.map { |row| row.fetch(:ok) }).to(eq([true, false]))
      expect(codes(rows.last)).to(eq(["duplicate"]))
    end
  end

  describe "08_tokenize" do
    it "segments with the supplied vocabulary" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "vocabulary.json")
        File.write(path, JSON.generate(words: %w[天氣 散步], chars: %w[天 氣 好]))
        rows, = capture(TWPipeline::Stages::Tokenize.new(vocabulary: path), jsonl(document("天氣好，散步。")))

        expect(rows.first.fetch(:tokens)).to(eq(%w[天氣 好 散步]))
      end
    end

    it "raises without a vocabulary" do
      expect { capture(TWPipeline::Stages::Tokenize.new, jsonl(document("天氣好"))) }
        .to(raise_error(TWPipeline::Error))
    end
  end

  describe "09_count" do
    it "writes one table per order with a floor" do
      Dir.mktmpdir do |directory|
        records = Array.new(4) { |index| {id: "s#{index}", tokens: %w[提供 相關 細節]} }
        stage = TWPipeline::Stages::Count.new(out: directory, orders: [1, 2], floor: 3)
        _, result = capture(stage, jsonl(*records))

        expect(result.fetch(:records)).to(eq(4))
        unigrams = File
          .readlines(File.join(directory, "token_1gram.tsv"))
          .map { |line| line.chomp.split("\t") }

        expect(unigrams.sort_by(&:last)).to(eq([%w[4 提供], %w[4 相關], %w[4 細節]]))
        expect(File.readlines(File.join(directory, "token_2gram.tsv")).length).to(eq(2))
      end
    end
  end
end
