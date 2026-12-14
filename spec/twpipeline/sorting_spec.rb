# frozen_string_literal: true

RSpec.describe TWPipeline::Sorting do
  around { |example| in_work_directory { example.run } }

  before { TWPipeline.resources = TWPipeline::Resources.detect(cores: 2, memory: "64M") }

  describe ".tally" do
    it "ranks by count then key and applies the floor" do
      path = File.join(ENV["TWP_WORK"], "counts.tsv")
      result = described_class.tally(path, floor: 2) do |push|
        %w[乙 甲 甲 丙 乙 甲].each { |key| push.call(key) }
      end

      expect(result).to(eq(keys_written: 6, rows: 2))
      expect(File.readlines(path).map { |line| line.chomp.split("\t") }).to(eq([%w[3 甲], %w[2 乙]]))
    end

    it "counts distinct parts per key from files when collapsing" do
      input = File.join(ENV["TWP_WORK"], "grams.txt")
      File.write(input, "提供 相關\ta\n提供 相關\ta\n提供 相關\tb\n細節\ta\n")
      path = File.join(ENV["TWP_WORK"], "counts.tsv")
      described_class.tally(path, collapse: true, inputs: [input])

      expect(File.readlines(path).map { |line| line.chomp.split("\t") }).to(eq([["2", "提供 相關"], %w[1 細節]]))
    end

    it "raises when any program of the pipeline fails" do
      path = File.join(ENV["TWP_WORK"], "counts.tsv")
      allow(described_class).to(receive(:program).and_return("false"))

      expect { described_class.tally(path) { |push| push.call("甲") } }.to(
        raise_error(TWPipeline::Error, /sort pipeline/)
      )
    end
  end

  describe ".sorted" do
    it "streams its input back in byte order" do
      result = described_class.sorted(-> (io) { %w[乙 甲 a].each { |line| io.puts(line) } }) { |io| io.read.split }

      expect(result).to(eq(%w[a 乙 甲].sort_by(&:b)))
    end
  end

  describe "beyond the in-memory buffer" do
    let(:small) { TWPipeline::Resources.new(cores: 2, memory_bytes: 80 * 1024) }
    let(:keys) do
      random = Random.new(7)
      Array.new(20_000) { "#{%w[甲 乙 丙 a b].sample(random: random)}\t#{random.rand(4000)}\t#{random.rand(3)}" }
    end

    def feed(lines) = -> (io) { lines.each { |line| io.puts(line) } }

    def sealed
      tmp = TWPipeline.work.join("tmp").tap(&:mkpath)
      saved = $stderr.dup
      tmp.chmod(0o500)
      $stderr.reopen(File::NULL, "w")
      yield
    ensure
      $stderr.reopen(saved)
      tmp.chmod(0o700)
    end

    it "sorts input larger than its buffer byte for byte like an in-memory sort, ties included" do
      expect(keys.length - keys.uniq.length).to(be > 1000)
      expect(small.sort_buffer).to(eq("64K"))
      expect(described_class.sorted(feed(keys), resources: small) { |io| io.read.lines(chomp: true) }).to(
        eq(keys.sort_by(&:b))
      )
    end

    it "needs temporary files above its buffer and none below it" do
      skip("a superuser writes into a sealed directory") if Process.uid.zero?
      allow(described_class).to(receive(:compression).and_return([]))

      sealed do
        expect(described_class.sorted(feed(keys.first(50)), resources: small) { |io| io.read.lines.length }).to(eq(50))
        expect { described_class.sorted(feed(keys), resources: small) { |io| io.read } }.to(
          raise_error(TWPipeline::Error, /sort/)
        )
        expect {
          described_class.tally(File.join(ENV["TWP_WORK"], "t.tsv"), resources: small) { |push| keys.each(&push) }
        }
          .to(raise_error(TWPipeline::Error, /sort pipeline/))
      end
    end

    it "tallies input larger than its buffer like a hash count, ranking ties by key bytes" do
      path = File.join(ENV["TWP_WORK"], "tally.tsv")
      result = described_class.tally(path, floor: 2, resources: small) { |push| keys.each(&push) }
      expected = keys.tally.select { |_, count| count >= 2 }.sort_by { |key, count| [-count, key.b] }

      expect(result).to(eq(keys_written: keys.length, rows: expected.length))
      expect(File.read(path)).to(eq(expected.map { |key, count| "#{count}\t#{key}\n" }.join))
    end
  end

  describe ".sort" do
    it "carries the declared budget in the flags" do
      command = described_class.sort(share: 2)

      expect(command).to(include("-S 26214K"))
      expect(command).to(include("--parallel 2"))
    end
  end

  describe "tools" do
    around do |example|
      saved = [
        described_class.instance_variable_get(:@program),
        described_class.instance_variable_get(:@compression),
        ENV["TWP_SORT"]
      ]
      described_class.instance_variable_set(:@program, nil)
      described_class.instance_variable_set(:@compression, nil)
      ENV.delete("TWP_SORT")
      example.run
    ensure
      described_class.instance_variable_set(:@program, saved[0])
      described_class.instance_variable_set(:@compression, saved[1])
      ENV["TWP_SORT"] = saved[2]
    end

    it "falls back to sort without gsort and compresses nothing without zstd" do
      allow(described_class).to(receive(:system).and_return(false))

      expect([described_class.program, described_class.compression]).to(eq(["sort", []]))
    end

    it "prefers gsort and zstd when they are installed" do
      allow(described_class).to(receive(:system).and_return(true))

      expect([described_class.program, described_class.compression]).to(eq(["gsort", ["--compress-program=zstd"]]))
    end

    it "raises when the sort program stops reading its input" do
      allow(described_class).to(receive(:program).and_return("true"))
      lines = Array.new(100_000) { |index| "第#{index}行" }

      expect { described_class.sorted(-> (io) { lines.each { |line| io.puts(line) } }) { |io| io.read } }.to(
        raise_error(TWPipeline::Error, /sort closed its input/)
      )
      expect { described_class.tally(File.join(ENV["TWP_WORK"], "t.tsv")) { |push| lines.each(&push) } }.to(
        raise_error(TWPipeline::Error, /closed its input/)
      )
    end
  end
end
