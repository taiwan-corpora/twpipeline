# frozen_string_literal: true

RSpec.describe TWPipeline::Stages do
  describe "01_ingest" do
    def hplt(id, url, **registers) = JSON.generate(
      u: url,
      id: id,
      text: "今天天氣很好",
      "web-register": registers
    )

    it "excludes machine translation and withholds weak machine translation and promotion" do
      lines = [
        hplt("plain", "https://a.tw/1", MT: 0.1, IP: 0.2),
        hplt("translated", "https://a.tw/2", MT: 0.45),
        hplt("weak", "https://a.tw/3", MT: 0.35),
        hplt("advert", "https://a.tw/4", MT: 0.1, IP: 0.75),
        hplt("foreign", "https://a.com/5", MT: 0.0)
      ]
      rows, counts = capture(TWPipeline::Stages::Ingest.new, StringIO.new(lines.join("\n")))

      expect(rows.map { |row| [row.fetch(:id), row.fetch(:withheld)] }).to(
        eq([["plain", false], ["weak", true], ["advert", true]])
      )
      expect(counts).to(include(read: 5, gated: 4, excluded: 1, written: 3))
    end

    it "takes its register thresholds from the command line" do
      line = hplt("weak", "https://a.tw/3", MT: 0.35)
      stage = TWPipeline::Stages::Ingest.new(thresholds: {excluded_machine_translation: 0.3})

      expect(capture(stage, StringIO.new(line)).first).to(be_empty)
    end
  end

  describe "blank lines and empty input" do
    around { |example| in_work_directory { example.run } }

    it "skips blank lines in every stage that reads line by line" do
      blank = "\n  \n"
      record = JSON.generate(document("今天天氣很好我們去散步。", doc: "d1"))

      expect(capture(TWPipeline::Stages::Normalize.new, StringIO.new("#{blank}#{record}#{blank}")).first.length).to(
        eq(1)
      )
      expect(capture(TWPipeline::Stages::Segment.new, StringIO.new("#{blank}#{record}")).last).to(include(sentences: 1))
      expect(capture(TWPipeline::Stages::Evidence.new, StringIO.new("#{record}#{blank}")).first.length).to(eq(1))
      expect(capture(TWPipeline::Stages::Dedup.new, StringIO.new("#{blank}#{record}")).last).to(include(sentences: 1))
    end

    it "writes nothing for an empty input" do
      expect(capture(TWPipeline::Stages::Evidence.new, StringIO.new("")).last).to(eq({}))
      expect(capture(TWPipeline::Stages::Screen.new, StringIO.new("")).last).to(eq(hot_shingles: 0))
    end

    it "raises on an unknown source" do
      expect { capture(TWPipeline::Stages::Ingest.new(source: "commoncrawl"), StringIO.new("{}")) }.to(
        raise_error(TWPipeline::Error, /unknown source: commoncrawl/)
      )
    end
  end

  describe "02_normalize" do
    it "rewrites punctuation and records that it did" do
      rows, = capture(TWPipeline::Stages::Normalize.new, jsonl(document("他說“好”...")))

      expect(rows.first.fetch(:text)).to(eq("他說「好」……"))
      expect(rows.first.fetch(:normalized)).to(be(true))
    end
  end

  describe "03_segment" do
    it "writes the sentences that pass the shape check, with their document's unit" do
      rows, counts = capture(
        TWPipeline::Stages::Segment.new,
        jsonl(document("今天天氣很好我們去散步。好。明天再說吧我們回家。", withheld: true))
      )

      expect(counts).to(include(documents: 1, sentences: 2))
      expect(rows.map { |row| row.fetch(:id) }).to(eq(%w[d1#0 d1#2]))
      expect(rows.first).to(include(doc: "d1", unit: "example.tw", kind: "domain", withheld: true))
    end
  end

  describe "04_script" do
    it "flags a simplified sentence" do
      rows, = capture(TWPipeline::Stages::Script.new, jsonl(document("这个政策有没有经过评估")))

      expect(rows.first.fetch(:ok)).to(be(false))
      expect(codes(rows.first)).to(include("simplified"))
    end

    it "refuses --drop, which would hide the rejection from 06_evidence and 09_screen" do
      expect { TWPipeline::Stages::Script.new(drop: true) }.to(raise_error(TWPipeline::Error, /09_screen/))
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
    let(:marked) { "行政院昨天公布了新的政策方向" }

    it "rejects a block without Taiwan evidence" do
      plain = Array.new(4) { |index| document("今天天氣很好我們出去走走", id: "d#{index}", doc: "d1") }
      rows, counts = capture(TWPipeline::Stages::Evidence.new, jsonl(*plain))

      expect(counts.fetch(:rejected)).to(eq(4))
      expect(codes(rows.first)).to(include("no_taiwan_evidence"))
    end

    it "keeps a block carrying Taiwan markers" do
      records = Array.new(4) { |index| document(marked, id: "d#{index}", doc: "d1") }

      expect(capture(TWPipeline::Stages::Evidence.new, jsonl(*records)).last.fetch(:kept)).to(eq(4))
    end

    it "judges documents as separate blocks" do
      records = [
        document(marked, id: "a0", doc: "a"),
        document("今天天氣很好我們出去走走", id: "b0", doc: "b")
      ]
      rows, counts = capture(TWPipeline::Stages::Evidence.new, jsonl(*records))

      expect(counts.fetch(:blocks)).to(eq(2))
      expect(rows.map { |row| row.fetch(:ok) }).to(eq([true, false]))
    end

    def block(size, rejects, **options)
      records = Array.new(size) do |index|
        rejected = index < rejects
        document(rejected ? "这个政策有没有经过评估" : marked, id: "a#{index}", doc: "a", ok: !rejected)
      end

      rows, = capture(TWPipeline::Stages::Evidence.new(**options), jsonl(*records))
      rows.reject { |row| row[:text] == "这个政策有没有经过评估" }.all? { |row| row[:ok] }
    end

    it "keeps a block in which at most 1 % of the records were rejected" do
      expect(block(100, 1)).to(be(true))
      expect(block(100, 2)).to(be(false))
      expect(block(99, 1)).to(be(false))
    end

    it "takes the share of rejected records a block bears from --block-tolerance" do
      expect(block(3, 2, block_tolerance: 1.0)).to(be(true))
      expect(block(100, 1, block_tolerance: 0.0)).to(be(false))
    end

    it "marks every record of a contaminated block" do
      rows, = capture(
        TWPipeline::Stages::Evidence.new,
        jsonl(document(marked, id: "a0", doc: "a"), document("这个政策", id: "a1", doc: "a", ok: false))
      )

      expect(rows.map { |row| codes(row) }).to(all(include("contaminated_block")))
    end

    it "counts Taiwan evidence over the sentences not yet rejected" do
      records = [
        document("今天天氣很好我們出去走走", id: "a0", doc: "a"),
        document("行政院 健保卡 捷運 機車", id: "a1", doc: "a", ok: false)
      ]
      rows, = capture(TWPipeline::Stages::Evidence.new(block_tolerance: 1.0), jsonl(*records))

      expect(codes(rows.first)).to(eq(["no_taiwan_evidence"]))
    end

    def evidence_rows(texts, **options)
      records = texts.each_with_index.map { |text, index| document(text, id: "a#{index}", doc: "a") }
      capture(TWPipeline::Stages::Evidence.new(**options), jsonl(*records)).first
    end

    it "sums the evidence of each sentence, so no term spans two sentences" do
      rows = evidence_rows(%w[我們明天下午要去臺 南火車站找朋友吃飯。])

      expect(TWFilter::Evidence.count("我們明天下午要去臺南火車站找朋友吃飯。")).to(eq(1))
      expect(rows.map { |row| codes(row) }).to(all(eq(["no_taiwan_evidence"])))
      expect(rows.first.dig(:findings, 0, :detail)).to(eq("0.00"))
    end

    it "records the block's summed evidence on each kept record" do
      rows = evidence_rows(
        %w[
          我們下班以後騎機車去夜市。
          高雄跟臺南的捷運都很方便。
          今天天氣很好我們出去走走。
        ]
      )

      expect(rows.map { |row| row.fetch(:evidence) }).to(eq([4, 4, 4]))
    end

    it "takes a record without an ok field as a candidate and one without text as empty" do
      records = [{id: "a0", doc: "a", text: "高雄的夜景很漂亮。"}, {id: "a1", doc: "a"}]
      rows, counts = capture(TWPipeline::Stages::Evidence.new, jsonl(*records))

      expect(counts).to(eq(blocks: 1, kept: 2))
      expect(rows.map { |row| row.fetch(:evidence) }).to(eq([1, 1]))
    end

    it "requires the policy's evidence per 100 records" do
      texts = ["高雄的夜景很漂亮。"] + Array.new(99, "今天天氣很好我們出去走走。")
      strict = TWFilter::Policy.corpus.with(evidence_per_100: 2.0)

      expect(evidence_rows(texts).count { |row| row[:ok] }).to(eq(100))
      expect(evidence_rows(texts, policy: strict).count { |row| row[:ok] }).to(eq(0))
    end

    it "counts only the terms at or above the policy's evidence dominance" do
      texts = %w[颱風明天會經過臺北大家要小心。]
      recall = TWFilter::Policy.corpus.with(evidence_dominance: 2.0)

      expect(TWFilter::Policy.corpus.evidence_dominance).to(eq(3.0))
      expect(codes(evidence_rows(texts).first)).to(eq(["no_taiwan_evidence"]))
      expect(evidence_rows(texts, policy: recall).first).to(include(ok: true, evidence: 1))
    end

    describe "where it overlaps TWFilter::Block.judge" do
      plain = "今天天氣很好我們出去走走。"
      windows = {
        "split term" => %w[我們明天下午要去臺 南火車站找朋友吃飯。],
        "recall-only term" => ["颱風明天會經過臺北大家要小心。", plain],
        "precision term" => ["高雄的夜景很漂亮。", plain],
        "one hit short of 150 sentences" => ["高雄的夜景很漂亮。"] + Array.new(149, plain),
        "two hits in 200 sentences" => ["高雄的夜景很漂亮。", "臺南的小吃很好吃。"] +
          Array.new(198, plain),
        "rejected member" => ["高雄的夜景很漂亮。", "这个政策有没有经过评估。", plain],
        "no evidence" => Array.new(3, plain)
      }

      def kept(texts, policy)
        records = texts.each_with_index.map { |text, index|
          document(text, id: "w#{index}", doc: "w", ok: TWFilter.examine(text, policy: policy).ok?)
        }
        stage = TWPipeline::Stages::Evidence.new(
          policy: policy,
          block: texts.length,
          block_tolerance: policy.block_tolerance
        )
        capture(stage, jsonl(*records)).first.select { |row| row[:ok] }.map { |row| row[:text] }
      end

      [3.0, 2.0].product(windows.to_a).each do |dominance, (name, texts)|
        it "keeps what it keeps at dominance #{dominance}: #{name}" do
          policy = TWFilter::Policy.corpus.with(evidence_dominance: dominance)

          expect(kept(texts, policy)).to(eq(TWFilter::Block.judge(texts, policy: policy)))
        end
      end

      it "keeps and rejects at both operating points" do
        verdicts = [3.0, 2.0].to_h { |dominance|
          policy = TWFilter::Policy.corpus.with(evidence_dominance: dominance)
          [dominance, windows.transform_values { |texts| kept(texts, policy).any? }]
        }

        expect(verdicts.transform_values { |row| row.select { |_, keep| keep }.keys }).to(
          eq(
            3.0 => ["precision term", "two hits in 200 sentences"],
            2.0 => ["recall-only term", "precision term", "two hits in 200 sentences"]
          )
        )
      end
    end
  end

  describe "07_dedup" do
    let(:loan) { "最快審核過後一天就撥款" }

    it "keeps each sentence once per unit, whatever the input order" do
      records = [
        document(loan, id: "a#0", doc: "a", unit: "x.pixnet.net", withheld: true),
        document(loan, id: "b#0", doc: "b", unit: "x.pixnet.net"),
        document(loan, id: "c#0", doc: "c", unit: "y.pixnet.net", ok: false),
        document(loan, id: "d#0", doc: "d", unit: "y.pixnet.net", withheld: true)
      ]
      forward, counts = capture(TWPipeline::Stages::Dedup.new, jsonl(*records))
      backward, = capture(TWPipeline::Stages::Dedup.new, jsonl(*records.reverse))

      expect(forward).to(eq(backward))
      expect(forward.map { |row| row.slice(:unit, :doc, :ok, :withheld).values }).to(
        eq([["x.pixnet.net", "b", true, false], ["y.pixnet.net", "d", true, true]])
      )
      expect(counts).to(include(read: 4, sentences: 2, live: 1, withheld: 1))
    end

    it "deduplicates more lines than its buffers hold and settles ties on every sort key by bytes" do
      in_work_directory do
        TWPipeline.resources = TWPipeline::Resources.new(cores: 2, memory_bytes: 80 * 1024)
        random = Random.new(11)
        records = Array.new(6000) do
          doc = "d#{random.rand(12)}"
          document(
            "第#{random.rand(40)}句：#{loan}",
            id: "#{doc}##{random.rand(3)}",
            doc: doc,
            unit: "u#{random.rand(4)}.tw",
            kind: "domain",
            ok: random.rand(4).positive?,
            withheld: random.rand(3).zero?
          )
        end

        rank = -> (record) { record[:ok] ? (record[:withheld] ? 1 : 0) : 2 }
        expected = records
          .group_by { |record| [record[:unit], record[:text]] }
          .map { |_, group| group.min_by { |record| [rank.(record), record[:doc], record[:id]] } }
          .sort_by { |record| [JSON.generate(record[:unit]), JSON.generate(record[:text])] }
          .map { |record| [record[:id], record[:unit], record[:text], rank.(record) < 2, rank.(record) == 1] }
        rows, counts = capture(TWPipeline::Stages::Dedup.new, jsonl(*records))

        expect(records.length - records.uniq.length).to(be > 100)
        expect(rows.map { |row| row.values_at(:id, :unit, :text, :ok, :withheld) }).to(eq(expected))
        expect(counts).to(include(read: 6000, sentences: expected.length))
      end
    end

    it "gives the same result on its own output as on its input" do
      records = Array.new(3) { |index| document(loan, id: "d#{index}#0", doc: "d#{index}", unit: "u#{index % 2}.tw") }
      once, = capture(TWPipeline::Stages::Dedup.new, jsonl(*records))
      twice, = capture(TWPipeline::Stages::Dedup.new, jsonl(*once))

      expect(twice).to(eq(once))
    end
  end

  describe "08_tokenize" do
    around { |example| in_work_directory { example.run } }

    def vocabulary(directory, words)
      File.join(directory, "vocabulary.json").tap { |path| File.write(path, JSON.generate(words: words)) }
    end

    def tokenizer(path, **options)
      TWPipeline::Stages::Tokenize.new(vocabulary: path, vocabulary_sha256: digest(path), **options)
    end

    def digest(path) = TWPipeline::Segmenter.load(path).digest

    it "segments each Han run on its own and leaves rejected sentences alone" do
      path = vocabulary(ENV["TWP_WORK"], %w[天氣 散步])
      records = [
        sentence("天氣好，散步。", unit: "a.tw"),
        sentence("天氣好", unit: "a.tw", withheld: true),
        sentence("天氣好", unit: "a.tw", ok: false)
      ]
      rows, = capture(tokenizer(path), jsonl(*records))

      expect(rows.map { |row| row[:tokens] }).to(eq([[%w[天氣 好], %w[散步]], [%w[天氣 好]], nil]))
    end

    it "refuses a vocabulary other than the recorded one" do
      path = vocabulary(ENV["TWP_WORK"], %w[天氣])

      expect { capture(TWPipeline::Stages::Tokenize.new(vocabulary: path), jsonl(sentence("天氣", unit: "a.tw"))) }
        .to(raise_error(TWPipeline::Error, /SHA-256/))
    end

    it "fits the same model whatever the input order, and segments alike after a restore" do
      path = vocabulary(ENV["TWP_WORK"], %w[明天 天氣 天天 氣象])
      texts = (1..200).map { |index| "明天天氣#{"天天" * (index % 3)}氣象第#{index}" }
      records = texts.map { |text| sentence(text, unit: "a.tw") }
      out = File.join(ENV["TWP_WORK"], "fit")
      capture(tokenizer(path, out: out), jsonl(*records))
      forward = File.read(File.join(out, "model.json"))
      rows, = capture(tokenizer(path, out: out), jsonl(*records.reverse))
      restored, = capture(tokenizer(path, model: File.join(out, "model.json")), jsonl(*records.reverse))

      expect(File.read(File.join(out, "model.json"))).to(eq(forward))
      expect(restored).to(eq(rows))
    end
  end
end
