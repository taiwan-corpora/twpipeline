# frozen_string_literal: true

require "twpipeline/cli"

RSpec.describe "The pipeline from an HPLT shard to n-gram tables" do
  SETTINGS = %w[--memory 64M --quiet --threshold shingle_spread=3 --orders 1,2,3,4 --floor 1 --drop].freeze

  def self.pipeline(root, name, cores:, tokenizer:)
    directory = File.join(root, name)
    Dir.mkdir(directory)
    ENV["TWP_BENCHMARKS"] = File.join(directory, "benchmarks.jsonl")
    argv = [
      *SETTINGS,
      "--cores",
      cores.to_s,
      "--input",
      File.join(root, "shard.jsonl"),
      *tokenizer,
      "--out",
      directory,
      "run"
    ]
    status = TWPipeline::CLI.call(argv)
    raise "pipeline #{name} exited with #{status}" unless status.zero?

    directory
  end

  def self.prepare(root)
    Crawl.write(File.join(root, "shard.jsonl"))
    model = Crawl.model(File.join(root, "model.json"))
    vocabulary = File.join(root, "vocabulary.json")
    File.write(vocabulary, JSON.generate(words: Crawl::VOCABULARY))
    digest = TWPipeline::Segmenter.load(vocabulary).digest
    {
      model: ["--model", model, "--vocabulary-sha256", digest],
      fit: ["--vocabulary", vocabulary, "--vocabulary-sha256", digest]
    }
  end

  def self.isolated
    names = %w[TWP_WORK TWP_BENCHMARKS TWP_CHUNK_BYTES]
    saved = ENV.values_at(*names)
    root = Dir.mktmpdir("twpipeline")
    ENV["TWP_WORK"] = File.join(root, "work")
    ENV["TWP_CHUNK_BYTES"] = "2K"
    yield root
  ensure
    names.zip(saved).each { |name, value| ENV[name] = value }
  end

  def rows(name) = File.readlines(File.join(@directory, "#{name}.jsonl")).map { |line|
    JSON.parse(line, symbolize_names: true)
  }

  def facts(label) = File
    .readlines(File.join(@directory, "benchmarks.jsonl"))
    .map { |line| JSON.parse(line, symbolize_names: true) }
    .find { |sample| sample[:label] == label }

  def codes_of(name, id) = rows(name).find { |row| row[:id] == id }.fetch(:findings).map { |finding| finding[:code] }

  describe "against a brute-force recount of the same shard" do
    before(:context) do
      @root = Dir.mktmpdir("twpipeline")
      self.class.isolated do |root|
        @root = root
        @directory = self.class.pipeline(root, "model", cores: 1, tokenizer: self.class.prepare(root).fetch(:model))
      end

      @recount = Recount.new(Crawl.documents, costs: Crawl.costs, shingle_spread: 3).call
    end

    after(:context) { FileUtils.rm_rf(@root) }

    it "gates Taiwanese domains and platform accounts, and excludes or withholds by web register" do
      expected = @recount.kept_documents.map { |document|
        [document.id, document.unit, document.kind, @recount.withheld?(document)]
      }

      expect(rows("01_ingest").map { |row| row.values_at(:id, :unit, :kind, :withheld) }).to(eq(expected))
      expect(facts("01_ingest")).to(
        include(read: 28, gated: 24, excluded: 1, withheld_machine_translation: 1, withheld_promotion: 1, written: 23)
      )
    end

    it "rejects a contaminated block and a block without Taiwan evidence, and nothing else" do
      blocks = rows("06_evidence").group_by { |row| row[:doc] }.transform_values { |list|
        list.flat_map { |row| row[:findings].map { |finding| finding[:code] } }.grep(/block|evidence/).uniq
      }

      expect(blocks.reject { |_, found| found.empty? }).to(
        eq("hplt-03" => ["contaminated_block"], "hplt-07" => ["no_taiwan_evidence"])
      )
      expect(rows("06_evidence").map { |row| row.values_at(:id, :ok) }).to(
        eq(@recount.sentences.map { |sentence| [sentence.id, sentence.ok] })
      )
    end

    it "keeps each sentence once per unit, preferring a live copy to a withheld one" do
      expected = @recount.deduplicated.map { |sentence| sentence.to_h.slice(:id, :unit, :text, :ok, :withheld) }

      expect(rows("07_dedup").map { |row| row.slice(:id, :unit, :text, :ok, :withheld) }).to(eq(expected))
      expect(facts("07_dedup")).to(include(read: @recount.sentences.length, sentences: expected.length))
    end

    it "segments every surviving sentence as the cheapest of all its segmentations" do
      expected = @recount.deduplicated.to_h { |sentence|
        [sentence.id, sentence.ok ? @recount.tokenized(sentence).tokens : nil]
      }

      expect(rows("08_tokenize").to_h { |row| [row[:id], row[:tokens]] }).to(eq(expected))
    end

    it "keeps 〇 and characters beyond U+9FFF inside their Han run" do
      tokens = rows("08_tokenize").to_h { |row| [row[:text], row[:tokens]] }

      expect(tokens.fetch("捷運在民國一〇五年開通。")).to(eq([%w[捷運 在 民國 一 〇 五年 開通]]))
      expect(tokens.fetch("老師說𪚥這個字很少見。")).to(eq([%w[老師 說 𪚥 這個 字 很 少 見]]))
    end

    it "screens the units as the recount does" do
      table = File.readlines(File.join(@directory, "units.tsv")).map { |line| line.chomp.split("\t") }
      expected = @recount.units.values.map { |facts| facts.values.map(&:to_s) }

      expect(table.drop(1)).to(eq(expected))
      expect(table.drop(1).to_h { |row| [row.first, row.last] }).to(
        include(
          "12345.tw" => "all_digit",
          "xuite.net/farmer1" => "farm_account",
          "xuite.net/farmer3" => "farm_account",
          "artefact.org.tw" => "small_artefact",
          "promo.com.tw" => "kept",
          "taipeidaily.com.tw" => "kept"
        )
      )
    end

    it "drops withheld, rejected, gibberish, boilerplate and widespread sentences and keeps the rest" do
      kept = rows("10_operators").map { |row| row[:id] }

      expect(kept).to(eq(@recount.screened.map(&:id)))
      expect(kept).not_to(include("hplt-02#1", "hplt-04#0", "hplt-04#1", "hplt-10#0", "hplt-28#0"))
      expect(kept).to(include("hplt-01#0", "hplt-04#2", "hplt-28#3"))
    end

    it "makes one operator of mutual copies and hangs a small copier under its source" do
      operators = rows("10_operators").to_h { |row| [row[:unit], row[:operator]] }.reject { |unit, name| unit == name }

      expect(operators).to(eq(@recount.operators.reject { |unit, name| unit == name }))
      expect(operators).to(eq("bob.pixnet.net" => "alice.pixnet.net", "copycat.org.tw" => "dailynews.com.tw"))
    end

    it "counts each n-gram once per operator, exactly as the recount does" do
      summary = rows("11_count").first

      (1..4).each do |order|
        expect(File.read(File.join(@directory, "token_#{order}gram.tsv"))).to(eq(@recount.table(order)))
        expect(summary.dig(:orders, :"#{order}", :rows)).to(eq(@recount.table(order).lines.length))
      end

      expect(summary.slice(:records, :units, :operators, :tokens)).to(eq(@recount.summary))
    end
  end

  describe "at 1, 2 and 4 cores" do
    before(:context) do
      self.class.isolated do |root|
        @root = root
        tokenizers = self.class.prepare(root)
        @runs = [1, 2, 4].product(%i[model fit]).to_h do |cores, mode|
          [
            [cores, mode],
            self.class.pipeline(root, "#{mode}-#{cores}", cores: cores, tokenizer: tokenizers.fetch(mode))
          ]
        end
      end
    end

    after(:context) { FileUtils.rm_rf(@root) }

    def outputs(directory) = Dir
      .children(directory)
      .reject { |name| name == "benchmarks.jsonl" }
      .sort
      .to_h { |name| [name, File.binread(File.join(directory, name)).gsub(directory.b, "OUT")] }

    it "writes byte-identical stage outputs, unit tables, models and n-gram tables" do
      %i[model fit].each do |mode|
        first = outputs(@runs.fetch([1, mode]))

        expect(first.keys).to(include("09_screen.jsonl", "units.tsv", "token_4gram.tsv"))
        expect(first.fetch("token_2gram.tsv")).not_to(be_empty)
        expect(outputs(@runs.fetch([2, mode]))).to(eq(first))
        expect(outputs(@runs.fetch([4, mode]))).to(eq(first))
      end
    end
  end
end
