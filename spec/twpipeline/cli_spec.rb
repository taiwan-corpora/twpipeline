# frozen_string_literal: true

require "twpipeline/cli"

RSpec.describe TWPipeline::CLI do
  around do |example|
    in_work_directory do |directory|
      @directory = directory
      saved = ENV["TWP_BENCHMARKS"]
      ENV["TWP_BENCHMARKS"] = File.join(directory, "benchmarks.jsonl")
      example.run
    ensure
      ENV["TWP_BENCHMARKS"] = saved
    end
  end

  def invoke(*argv, input: "")
    stdin, stdout, stderr = $stdin, $stdout, $stderr
    $stdin = StringIO.new(input)
    $stdout = StringIO.new
    $stderr = StringIO.new
    status = described_class.call(["--cores", "1", "--memory", "64M", "--quiet", *argv])
    [status, $stdout.string, $stderr.string]
  ensure
    $stdin, $stdout, $stderr = stdin, stdout, stderr
  end

  def records(*rows) = rows.map { |row| JSON.generate(row) }.join("\n")

  it "forwards hyphenated count options to the stage" do
    rows = [
      {id: "a", unit: "one.tw", host: "one.tw", tokens: [%w[提供 相關 細節]]},
      {id: "b", unit: "one.tw", host: "one.tw", tokens: [%w[提供 相關 細節]]}
    ]
    status, = invoke(
      "--once-per",
      "host",
      "--orders",
      "3",
      "--floor",
      "1",
      "--out",
      @directory,
      "count",
      input: records(*rows)
    )

    expect(status).to(eq(0))
    expect(File.read(File.join(@directory, "token_3gram.tsv"))).to(eq("1\t提供 相關 細節\n"))
  end

  it "gates HPLT documents from a file" do
    path = File.join(@directory, "shard.jsonl")
    File.write(
      path,
      records({u: "https://a.tw/1", id: "1", text: "一"}, {u: "https://other.com/5", id: "5", text: "五"})
    )
    _, output = invoke("--input", path, "ingest")

    expect(output.lines.map { |line| JSON.parse(line).values_at("id", "unit", "withheld") }).to(
      eq([["1", "a.tw", false]])
    )
  end

  it "runs a range of stages and writes each stage's output" do
    document = {
      id: "d1",
      source: "test",
      host: "a.tw",
      text: "他說“好”...明天我們再說吧。",
      ok: true,
      findings: []
    }
    status, = invoke("run", "--from", "normalize", "--to", "segment", "--out", @directory, input: records(document))

    expect(status).to(eq(0))
    expect(Dir.children(@directory)).to(include("02_normalize.jsonl", "03_segment.jsonl"))
    expect(Dir.children(@directory).grep(/partial/)).to(be_empty)
    sentences = File.readlines(File.join(@directory, "03_segment.jsonl")).map { |line| JSON.parse(line)["text"] }
    expect(sentences).to(eq(["明天我們再說吧。"]))
  end

  it "leaves a failed stage's output under its partial name" do
    status, _, error = invoke("run", "--from", "normalize", "--to", "segment", "--out", @directory, input: "{broken\n")

    expect(status).to(eq(1))
    expect(error).to(include("malformed JSONL"))
    expect(Dir.children(@directory)).to(include("02_normalize.jsonl.partial"))
    expect(Dir.children(@directory)).not_to(include("02_normalize.jsonl"))
  end

  it "applies --drop in run only from 09_screen on" do
    sentences = [
      {
        id: "s1",
        doc: "d1",
        unit: "a.tw",
        kind: "domain",
        text: "这个政策有没有经过评估",
        ok: false,
        withheld: false,
        findings: []
      }
    ]
    status, = invoke(
      "run",
      "--from",
      "screen",
      "--to",
      "screen",
      "--drop",
      "--out",
      @directory,
      input: records(*sentences)
    )

    expect(status).to(eq(0))
    expect(File.read(File.join(@directory, "09_screen.jsonl"))).to(be_empty)
    expect(invoke("--drop", "script", input: "").first).to(eq(1))
  end

  it "overrides a threshold by name and rejects unknown names" do
    line = JSON.generate(u: "https://a.tw/3", id: "3", text: "三", "web-register": {MT: 0.35})
    _, kept = invoke("ingest", input: line)
    _, excluded = invoke("--threshold", "excluded_machine_translation=0.3", "ingest", input: line)
    status, _, error = invoke("--threshold", "nonsense=1", "ingest", input: line)

    expect([kept.lines.length, excluded.lines.length]).to(eq([1, 0]))
    expect(status).to(eq(1))
    expect(error).to(include("unknown threshold: nonsense"))
  end

  it "checks raw lines and prints one report per line" do
    _, output = invoke(
      "check",
      input: "這個政策有沒有經過完整評估？\n\n请把这个信息转发给同事\n"
    )

    expect(output.lines.map { |line| JSON.parse(line)["ok"] }).to(eq([true, false]))
  end

  it "sets the evidence dominance of the policy from --evidence-dominance" do
    input = "颱風明天會經過臺北大家要小心。\n"
    evidence = -> (*argv) { JSON.parse(invoke(*argv, "check", input: input)[1]).fetch("evidence") }

    expect([evidence.call, evidence.call("--evidence-dominance", "3"), evidence.call("--evidence-dominance", "2")]).to(
      eq([0, 0, 1])
    )
    expect(evidence.call("--policy", "publishable", "--evidence-dominance", "2.0")).to(eq(1))
  end

  it "passes the evidence dominance to 06_evidence" do
    line = JSON.generate(document("颱風明天會經過臺北大家要小心。", doc: "d1"))
    verdict = -> (*argv) { JSON.parse(invoke(*argv, "evidence", input: line)[1]).fetch("ok") }

    expect([verdict.call, verdict.call("--evidence-dominance", "2")]).to(eq([false, true]))
  end

  it "rejects an evidence dominance below 1 with status 1" do
    status, output, error = invoke("--evidence-dominance", "0.5", "check", input: "臺北\n")

    expect([status, output]).to(eq([1, ""]))
    expect(error).to(eq("twpipeline: evidence dominance must be a number of at least 1.0, got 0.5\n"))
  end

  it "prints the provenance of the code, the lists and twfilter" do
    _, output = invoke("provenance")

    expect(JSON.parse(output)).to(include("twpipeline" => TWPipeline::VERSION, "lists" => include("blocklist.txt")))
  end

  it "records the effective policy and 06 settings in the provenance" do
    record = JSON.parse(invoke("provenance")[1])

    expect(record.fetch("policy")).to(
      eq(
        TWFilter::Policy.corpus.to_h.transform_keys(&:to_s).merge(
          "preset" => "corpus",
          "han_range" => [6, 60],
          "max_tier" => "rare",
          "punctuation" => "wide"
        )
      )
    )
    expect(record.fetch("policy").keys.first).to(eq("preset"))
    expect(record.fetch("settings")).to(
      eq(
        "block" => 300,
        "group" => "doc",
        "thresholds" => TWPipeline::Stage.thresholds.transform_keys(&:to_s),
        "count" => {"orders" => [1, 2, 3, 4], "floor" => 20, "unit" => "token", "once_per" => "operator"}
      )
    )
    expect(record).not_to(include("model"))
  end

  it "records the count options, so a different floor, order, unit or key gives a different record" do
    base = invoke("provenance")[1]
    variants = [%w[--floor 5], %w[--orders 1,2], %w[--unit char], %w[--once-per doc]].map { |option|
      invoke(*option, "provenance")[1]
    }

    expect(invoke("--orders", "4,3,2,1", "--floor", "20", "--unit", "token", "--once-per", "operator", "provenance")[1])
      .to(
        eq(base)
      )
    expect(([base] + variants).uniq.length).to(eq(5))
    expect(variants.map { |record| JSON.parse(record).dig("settings", "count") }).to(
      eq(
        [
          {"orders" => [1, 2, 3, 4], "floor" => 5, "unit" => "token", "once_per" => "operator"},
          {"orders" => [1, 2], "floor" => 20, "unit" => "token", "once_per" => "operator"},
          {"orders" => [1, 2, 3, 4], "floor" => 20, "unit" => "char", "once_per" => "operator"},
          {"orders" => [1, 2, 3, 4], "floor" => 20, "unit" => "token", "once_per" => "doc"}
        ]
      )
    )
    expect(variants.map { |record| JSON.parse(record).reject { |key, _| key == "settings" } }.uniq).to(
      eq([JSON.parse(base).reject { |key, _| key == "settings" }])
    )
  end

  it "records the digest of a saved segmentation model" do
    path = File.join(@directory, "model.json")
    File.write(path, "{}")

    expect(JSON.parse(invoke("--model", path, "provenance")[1]).fetch("model")).to(
      eq("path" => path, "sha256" => Digest::SHA256.hexdigest("{}"))
    )
  end

  it "gives builds at the two operating points different provenance, and equal settings the same bytes" do
    precision = invoke("provenance")[1]
    recall = invoke("--evidence-dominance", "2", "provenance")[1]

    expect(invoke("--evidence-dominance", "3.0", "provenance")[1]).to(eq(precision))
    expect(invoke("--evidence-dominance", "2", "provenance")[1]).to(eq(recall))
    expect(recall).not_to(eq(precision))
    expect(JSON.parse(recall).dig("policy", "evidence_dominance")).to(eq(2.0))
    expect(JSON.parse(recall).reject { |key, _| key == "policy" }).to(
      eq(JSON.parse(precision).reject { |key, _| key == "policy" })
    )
  end

  it "records the preset, block options and threshold overrides that a build is given" do
    argv = %w[
      --policy
      permissive
      --block
      100
      --group
      unit
      --threshold
      block_tolerance=0.5
      --block-tolerance
      0.05
      --threshold
      shingle_spread=3
      provenance
    ]
    record = JSON.parse(invoke(*argv)[1])

    expect(record.fetch("policy")).to(
      include("preset" => "permissive", "han_range" => [1, nil], "min_han_ratio" => 0.0)
    )
    expect(record.fetch("settings")).to(include("block" => 100, "group" => "unit"))
    expect(record.dig("settings", "thresholds")).to(
      include("block_tolerance" => 0.05, "shingle_spread" => 3, "farm_hits" => 3)
    )
  end

  it "normalizes an integral evidence dominance given through the library" do
    policy = TWFilter::Policy.corpus.with(evidence_dominance: 2)

    expect(TWPipeline.provenance(policy: policy).dig(:policy, :evidence_dominance)).to(eql(2.0))
  end

  it "reports an unknown stage or option on stderr with status 1" do
    status, _, error = invoke("nonsense")
    bad, _, complaint = invoke("--bogus", "stages")

    expect([status, bad]).to(eq([1, 1]))
    expect(error).to(start_with("twpipeline: unknown stage: nonsense"))
    expect(complaint).to(include("--bogus"))
  end

  it "prints its version" do
    stdout = $stdout
    $stdout = StringIO.new

    expect { described_class.call(["--version"]) }.to(raise_error(SystemExit) { |exit| expect(exit.status).to(eq(0)) })
    expect($stdout.string).to(eq("twpipeline #{TWPipeline::VERSION}\n"))
  ensure
    $stdout = stdout
  end

  it "prints the usage and exits without a command" do
    expect { invoke }.to(
      raise_error(SystemExit) { |exit|
        expect(exit.status).to(eq(1))
        expect(exit.message).to(start_with("usage: twpipeline [options] <command|stage>\n\ncommands: run, check"))
        expect(exit.message).to(include("stages:   01_ingest, 02_normalize", "--evidence-dominance RATIO"))
      }
    )
  end

  it "forwards the block options to 06_evidence" do
    lines = [
      document("高雄的夜景很漂亮。", id: "a0", doc: "a", unit: "u.tw"),
      document("今天天氣很好我們出去走走。", id: "b0", doc: "b", unit: "u.tw"),
      document("今天天氣很好我們出去走走。", id: "b1", doc: "b", unit: "u.tw"),
      document("这个政策有没有经过评估。", id: "b2", doc: "b", unit: "u.tw", ok: false)
    ]
    kept = -> (*argv) {
      output = invoke(*argv, "evidence", input: records(*lines))[1]
      output.lines.map { |line| JSON.parse(line) }.select { |row| row["ok"] }.map { |row| row["id"] }
    }

    expect(kept.call).to(eq(["a0"]))
    expect(kept.call("--group", "unit")).to(eq([]))
    expect(kept.call("--group", "unit", "--block-tolerance", "0.25")).to(eq(%w[a0 b0 b1]))
    expect(kept.call("--group", "unit", "--block-tolerance", "0.5", "--block", "1")).to(eq(["a0"]))
  end

  it "refuses a block size or tolerance that is not a number" do
    sizes = [%w[--block x], %w[--block-tolerance x], %w[--evidence-dominance x]].map { |option|
      invoke(*option, "evidence", input: "")
    }

    expect(sizes.map(&:first)).to(eq([1, 1, 1]))
    expect(sizes.map(&:last)).to(all(include("invalid argument")))
  end

  it "applies the policy named by --policy" do
    long = "#{"今天天氣很好我們出去走走" * 4}。"
    verdict = -> (*argv) { JSON.parse(invoke(*argv, "check", input: long)[1]).fetch("ok") }

    expect([verdict.call, verdict.call("--policy", "publishable"), verdict.call("--policy", "permissive")]).to(
      eq([true, false, true])
    )
    expect(invoke("--policy", "strict", "check", input: long).first).to(eq(1))
  end

  it "lists the stages and prints the resources" do
    _, stages = invoke("stages")
    _, resources = invoke("resources")

    expect(stages.lines.first).to(start_with("01_ingest"))
    expect(stages.lines.length).to(eq(11))
    expect(resources).to(eq("1 cores, 64M usable\n"))
  end

  it "asks for the resources under --ask" do
    status, output = invoke("--ask", "resources", input: "2\n128M\n")

    expect([status, output]).to(eq([0, "2 cores, 128M usable\n"]))
  end

  it "rejects a threshold without a number" do
    _, _, missing = invoke("--threshold", "excluded_machine_translation", "ingest")
    _, _, word = invoke("--threshold", "excluded_machine_translation=high", "ingest")

    expect([missing, word]).to(all(include("needs a number")))
  end

  it "reports each stage's measurements on stderr unless --quiet" do
    stdin, stdout, stderr = $stdin, $stdout, $stderr
    $stdin = StringIO.new(JSON.generate(id: "d", text: "好"))
    $stdout = StringIO.new
    $stderr = StringIO.new
    described_class.call(%w[--cores 1 --memory 64M normalize])

    expect(JSON.parse($stderr.string)).to(include("label" => "02_normalize", "read" => 1, "written" => 1))
  ensure
    $stdin, $stdout, $stderr = stdin, stdout, stderr
  end

  it "fails a run whose output file holds other bytes than the stage wrote" do
    allow_any_instance_of(Pathname).to(receive(:size).and_return(0))
    status, _, error = invoke("run", "--from", "normalize", "--to", "normalize", "--out", @directory, input: "{}")

    expect(status).to(eq(1))
    expect(error).to(match(/holds 0 bytes, the stage wrote \d+/))
  end

  it "counts a written line's newline once" do
    written = described_class::Written.new(StringIO.new)
    written.puts("ab\n")
    written.puts("c")

    expect(written.bytes).to(eq(5))
  end
end
