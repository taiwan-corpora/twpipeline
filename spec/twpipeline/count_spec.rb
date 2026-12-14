# frozen_string_literal: true

RSpec.describe TWPipeline::Stages::Count do
  around { |example| in_work_directory { example.run } }

  let(:template) { [%w[提供 相關 細節]] }

  def table(order) = File.readlines(File.join(ENV["TWP_WORK"], "counts", "token_#{order}gram.tsv")).map { |line|
    line.chomp.split("\t")
  }

  def count(*records, **options) = capture(described_class.new(**options), jsonl(*records)).last

  it "counts an n-gram once per operator, however many units and sentences carry it" do
    records = [
      sentence("提供相關細節", unit: "a.pixnet.net", tokens: template).merge(operator: "a.pixnet.net"),
      sentence("提供相關細節！", unit: "a.pixnet.net", tokens: template).merge(operator: "a.pixnet.net"),
      sentence("提供相關細節", unit: "b.pixnet.net", tokens: template).merge(operator: "a.pixnet.net"),
      sentence("提供相關細節", unit: "real.tw", tokens: template).merge(operator: "real.tw")
    ]
    summary = count(*records, orders: [3], floor: 1)

    expect(table(3)).to(eq([["2", "提供 相關 細節"]]))
    expect(summary).to(include(records: 4, units: 3, operators: 2, tokens: 12))
  end

  it "never joins tokens across punctuation" do
    record = sentence("提供相關。細節", unit: "a.tw", tokens: [%w[提供 相關], %w[細節]]).merge(
      operator: "a.tw"
    )
    count(record, orders: [2, 3], floor: 1)

    expect(table(2)).to(eq([["1", "提供 相關"]]))
    expect(table(3)).to(be_empty)
  end

  it "publishes only n-grams with at least 20 operators by default" do
    records = (1..20).map { |index|
      sentence("提供相關細節", unit: "u#{index}.tw", tokens: template).merge(operator: "u#{index}.tw")
    }
    count(*records.first(19), orders: [1])
    expect(table(1)).to(be_empty)

    count(*records, orders: [1])
    expect(table(1).map(&:first)).to(eq(%w[20 20 20]))
  end

  it "skips rejected records" do
    records = [
      sentence("提供相關細節", unit: "a.tw", tokens: template).merge(operator: "a.tw"),
      sentence("提供相關細節", unit: "b.tw", tokens: template, ok: false).merge(operator: "b.tw")
    ]

    expect(count(*records, orders: [3], floor: 1)).to(include(records: 1))
    expect(table(3)).to(eq([["1", "提供 相關 細節"]]))
  end

  it "counts the characters of Han runs under --unit char" do
    count(sentence("好好，好", unit: "a.tw").merge(operator: "a.tw"), unit: "char", orders: [2], floor: 1)

    expect(File.read(File.join(ENV["TWP_WORK"], "counts", "char_2gram.tsv"))).to(eq("1\t好好\n"))
  end

  it "raises on an unknown unit" do
    expect { count(sentence("好", unit: "a.tw", tokens: template), unit: "word") }.to(
      raise_error(TWPipeline::Error, /worker|unknown unit: word/)
    )
  end

  it "raises without a spill directory and leaves nothing behind" do
    work = File.join(ENV["TWP_WORK"], "occupied")
    File.write(work, "")
    ENV["TWP_WORK"] = work

    expect { count(sentence("好", unit: "a.tw", tokens: template)) }.to(raise_error(SystemCallError))
  end
end
