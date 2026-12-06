# frozen_string_literal: true

require "twpipeline/cli"

RSpec.describe TWPipeline::CLI do
  around do |example|
    Dir.mktmpdir do |directory|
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
      {id: "a", host: "one.tw", tokens: %w[提供 相關 細節]},
      {id: "b", host: "one.tw", tokens: %w[提供 相關 細節]}
    ]
    status, = invoke("--once-per", "host", "--orders", "3", "--out", @directory, "09_count", input: records(*rows))

    expect(status).to(eq(0))
    expect(File.read(File.join(@directory, "token_3gram.tsv"))).to(eq("1\t提供 相關 細節\n"))
  end

  it "gates HPLT documents with the allowlist, residue file and host cap" do
    allowlist = File.join(@directory, "allowlist.txt")
    residue = File.join(@directory, "residue.jsonl")
    File.write(allowlist, "example.com\n")
    lines = [
      {u: "https://a.tw/1", id: "1", text: "一"},
      {u: "https://a.tw/2", id: "2", text: "二"},
      {u: "https://www.example.com/3", id: "3", text: "三"},
      {u: "https://news.example.cn/4", id: "4", text: "四"},
      {u: "https://other.com/5", id: "5", text: "五"}
    ]
    _, output = invoke(
      "--allowlist",
      allowlist,
      "--residue",
      residue,
      "--host-cap",
      "1",
      "ingest",
      input: records(*lines)
    )

    kept = output.lines.map { |line| JSON.parse(line) }
    expect(kept.map { |record| [record["id"], record["gate"]] }).to(eq([%w[1 tld], %w[3 allowlist]]))
    expect(kept.first).not_to(have_key("keep"))
    expect(File.readlines(residue).map { |line| JSON.parse(line)["id"] }).to(eq(["5"]))
  end

  it "forwards the unit and the floor" do
    rows = Array.new(2) { |index| {id: "s#{index}", text: "好好"} }
    invoke("--unit", "char", "--orders", "1", "--floor", "4", "--out", @directory, "count", input: records(*rows))

    expect(File.read(File.join(@directory, "char_1gram.tsv"))).to(eq("4\t好\n"))
  end

  it "runs a range of stages and writes each stage's output" do
    document = {
      id: "d1",
      source: "test",
      host: "a.tw",
      text: "他說“好”...明天再說吧。",
      ok: true,
      findings: []
    }
    status, = invoke("run", "--from", "normalize", "--to", "segment", "--out", @directory, input: records(document))

    expect(status).to(eq(0))
    expect(Dir.children(@directory)).to(include("02_normalize.jsonl", "03_segment.jsonl", "benchmarks.jsonl"))
    sentences = File.readlines(File.join(@directory, "03_segment.jsonl")).map { |line| JSON.parse(line)["text"] }
    expect(sentences).to(eq(["他說「好」……", "明天再說吧。"]))
  end

  it "checks raw lines and prints one report per line" do
    _, output = invoke(
      "check",
      input: "這個政策有沒有經過完整評估？\n\n请把这个信息转发给同事\n"
    )

    expect(output.lines.map { |line| JSON.parse(line)["ok"] }).to(eq([true, false]))
  end

  it "reports an unknown stage on stderr with status 1" do
    status, _, error = invoke("nonsense")

    expect(status).to(eq(1))
    expect(error).to(start_with("twpipeline: unknown stage: nonsense"))
  end

  it "declares no option that is neither forwarded nor deliberately local" do
    local = %i[cores memory ask policy drop from to quiet]
    forwarded = %i[
      source
      input
      residue
      allowlist
      vocabulary
      out
      orders
      unit
      floor
      parts
      once_per
      block
      group
      ubiquity
      host_cap
    ]
    declared = described_class
      .new([])
      .send(:parser)
      .top
      .list
      .grep(OptionParser::Switch)
      .filter_map { |switch| switch.long.first&.delete_prefix("--")&.tr("-", "_")&.to_sym }

    expect(declared - forwarded - local).to(be_empty)
  end
end
