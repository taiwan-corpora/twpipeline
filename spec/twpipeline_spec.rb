# frozen_string_literal: true

RSpec.describe TWPipeline do
  describe "stage registry" do
    it "orders the eleven stages" do
      expect(TWPipeline::Stage.ordered.map(&:slug)).to(
        eq(
          %w[
            01_ingest
            02_normalize
            03_segment
            04_script
            05_lexicon
            06_evidence
            07_dedup
            08_tokenize
            09_screen
            10_operators
            11_count
          ]
        )
      )
    end

    it "resolves a stage without its number" do
      expect(TWPipeline::Stage.lookup("script")).to(eq(TWPipeline::Stages::Script))
    end

    it "raises a typed error for an unknown stage" do
      expect { TWPipeline::Stage.lookup("nonsense") }.to(raise_error(TWPipeline::Error))
    end
  end

  describe "data lists" do
    lists = {
      "artefacts.txt" => :split,
      "blocklist.txt" => :split,
      "spam_lexicon.txt" => :split,
      "corpus_words.txt" => :split,
      "boilerplate.txt" => :lines
    }

    it "covers every list in data/" do
      expect(TWPipeline::ROOT.glob("data/*.txt").map { |path| path.basename.to_s }).to(match_array(lists.keys))
    end

    lists.each do |name, layout|
      it "lists each entry of #{name} once" do
        text = TWPipeline.data(name).read
        entries = layout == :split ? text.split : text.each_line(chomp: true).reject(&:empty?)

        expect(entries).not_to(be_empty)
        expect(entries.tally.select { |_, count| count > 1 }.keys).to(eq([]))
      end
    end
  end

  describe "JSONL contract" do
    it "raises a typed error on malformed input" do
      expect { TWPipeline::Jsonl.parse("{broken") }.to(raise_error(TWPipeline::Error))
    end
  end

  describe "JSONL helpers" do
    it "yields one record per non-blank line, or an enumerator without a block" do
      io = StringIO.new("{\"a\":1}\n\n  \n{\"a\":2}\n")

      expect(TWPipeline::Jsonl.each(io).map { |record| record[:a] }).to(eq([1, 2]))
    end

    it "wraps a bare text as an accepted record" do
      expect(TWPipeline::Jsonl.wrap("好", source: "test", index: 3)).to(
        eq(id: "test:3", source: "test", text: "好", ok: true, findings: [])
      )
    end
  end

  describe "Bench" do
    it "reports zero cores for an instant sample and keeps the facts of a result that is not a hash" do
      sample = TWPipeline::Bench::Sample.new(label: "x", seconds: 0, cpu_seconds: 0.5, peak_rss_bytes: 1, facts: {})

      expect(sample.cores_used).to(eq(0.0))
      Dir.mktmpdir do |directory|
        saved = ENV["TWP_BENCHMARKS"]
        ENV["TWP_BENCHMARKS"] = File.join(directory, "b.jsonl")
        measured = TWPipeline::Bench.measure("y", rows: 3) { :done }

        expect(measured.facts).to(eq(rows: 3))
        expect(JSON.parse(File.read(ENV["TWP_BENCHMARKS"]))).to(include("label" => "y", "rows" => 3))
      ensure
        ENV["TWP_BENCHMARKS"] = saved
      end
    end
  end

  describe "Rusage" do
    after {
      if TWPipeline::Rusage.instance_variable_defined?(:@getrusage)
        TWPipeline::Rusage.remove_instance_variable(:@getrusage)
      end
    }

    it "reads a positive peak resident size" do
      expect(TWPipeline::Rusage.peak).to(be > 0)
    end

    it "reports zero when getrusage is missing or fails" do
      if TWPipeline::Rusage.instance_variable_defined?(:@getrusage)
        TWPipeline::Rusage.remove_instance_variable(:@getrusage)
      end

      allow(Fiddle).to(receive(:dlopen).and_raise(Fiddle::DLError))

      expect([TWPipeline::Rusage.available?, TWPipeline::Rusage.max_rss(0)]).to(eq([false, 0]))

      TWPipeline::Rusage.instance_variable_set(:@getrusage, -> (_who, _buffer) { -1 })

      expect(TWPipeline::Rusage.max_rss(0)).to(eq(0))
    end
  end
end
