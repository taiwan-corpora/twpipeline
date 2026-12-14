# frozen_string_literal: true

RSpec.describe TWPipeline::Stages::Operators do
  around { |example| in_work_directory { example.run } }

  def texts(name, count) = (1..count).map { |index|
    "#{name}的作者在第#{index}篇文章裡寫下了自己的旅行心得。"
  }

  def records(units) = units.flat_map { |unit, lines| lines.map { |text| sentence(text, unit: unit) } }

  def operators(units, **options)
    capture(described_class.new(**options), jsonl(*records(units))).first.to_h { |row| [row[:unit], row[:operator]] }
  end

  it "keeps two outlets apart when one small blog copies from both, and hangs the blog under the closer one" do
    a = texts("中央社", 100)
    b = texts("聯合報", 120)
    map = operators(
      {"cna.com.tw" => a, "udn.com" => b, "copier.pixnet.net" => a.first(6) + b.first(5) + texts("我", 1)}
    )

    expect(map).to(eq("cna.com.tw" => "cna.com.tw", "udn.com" => "udn.com", "copier.pixnet.net" => "cna.com.tw"))
  end

  it "makes one operator of farm accounts that share a tenth of each other" do
    shared = %w[ab ac bc].to_h { |pair| [pair, texts("農場#{pair}", 5)] }
    units = %w[a b c].to_h do |name|
      own = texts("帳號#{name}", 40)
      ["#{name}.pixnet.net", own + shared.select { |pair, _| pair.include?(name) }.values.flatten]
    end

    expect(operators(units).values.uniq).to(eq(["a.pixnet.net"]))
  end

  it "hangs a farm cluster under the outlet it copies from as a whole" do
    outlet = texts("自由時報", 200)
    shared = texts("農場", 6)
    units = {
      "ltn.com.tw" => outlet,
      "f1.pixnet.net" => texts("一號", 16) + shared + outlet.first(8),
      "f2.pixnet.net" => texts("二號", 24) + shared
    }

    expect(operators(units).values.uniq).to(eq(["ltn.com.tw"]))
  end

  it "does not link a pair sharing 15 % of the smaller unit and 3 % of the larger" do
    larger = texts("大", 200)
    map = operators({"large.tw" => larger, "small.tw" => larger.first(6) + texts("小", 34)})

    expect(map.values.uniq.length).to(eq(2))
  end

  it "gives the same operators whatever the input order" do
    a = texts("中央社", 100)
    units = {
      "cna.com.tw" => a,
      "x.pixnet.net" => a.first(8) + texts("甲", 10),
      "y.pixnet.net" => a.first(8) + texts("乙", 10)
    }
    rows = records(units)
    forward = capture(described_class.new, jsonl(*rows)).first.to_h { |row| [row[:unit], row[:operator]] }
    backward = capture(described_class.new, jsonl(*rows.shuffle(random: Random.new(7)))).first.to_h { |row|
      [row[:unit], row[:operator]]
    }

    expect(backward).to(eq(forward))
    expect(forward.values.uniq).to(eq(["cna.com.tw"]))
  end

  it "ignores sentences shared by more units than the limit" do
    shared = texts("轉貼", 10)
    units = %w[a b c].to_h { |name| ["#{name}.tw", shared] }

    expect(operators(units, thresholds: {operator_sentence_units: 2}).values.uniq).to(eq(%w[a.tw b.tw c.tw]))
  end

  it "leaves rejected records without an operator" do
    rows, = capture(described_class.new, jsonl(sentence(texts("中央社", 1).first, unit: "a.tw", ok: false)))

    expect(rows.first).not_to(have_key(:operator))
  end

  it "passes rejected records through unchanged when nothing is dropped" do
    line = JSON.generate(sentence(texts("中央社", 1).first, unit: "a.tw", ok: false))
    output = StringIO.new
    described_class.new.call(StringIO.new(line), output)

    expect(output.string).to(eq("#{line}\n"))
    expect(capture(described_class.new(drop: true), StringIO.new(line)).first).to(be_empty)
  end

  it "raises when its pair table cannot be built" do
    allow(TWPipeline::Sorting).to(receive(:tally).and_raise(TWPipeline::Error, "sort pipeline failed"))

    expect { operators({"a.tw" => texts("甲", 6)}) }.to(raise_error(TWPipeline::Error, /sort pipeline failed/))
  end

  it "ignores copying between units already merged into one cluster" do
    ac = texts("甲丙", 10)
    bc = texts("乙丙", 5)
    ab = texts("甲乙", 6)
    map = operators(
      {"a.tw" => ac + ab + texts("甲", 84), "b.tw" => bc + ab + texts("乙", 19), "c.tw" => ac + bc + texts("丙", 25)}
    )

    expect(map.values.uniq).to(eq(["a.tw"]))
  end

  it "never hangs a cluster under a smaller source it copies from" do
    xy = texts("某甲某乙", 20)
    xz = texts("某甲某丙", 5)
    map = operators(
      {"x.pixnet.net" => xy + xz, "y.com.tw" => xy + texts("某乙", 180), "z.com.tw" => xz + texts("某丙", 55)}
    )

    expect(map).to(eq("x.pixnet.net" => "x.pixnet.net", "y.com.tw" => "x.pixnet.net", "z.com.tw" => "z.com.tw"))
  end
end
