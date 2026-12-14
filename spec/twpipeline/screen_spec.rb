# frozen_string_literal: true

RSpec.describe TWPipeline::Stages::Screen do
  around { |example| in_work_directory { example.run } }

  let(:prose) { [%w[如果 你 今天 有空], %w[我們 一起 去 台北 車站 附近 吃 午餐 吧]] }
  let(:template) { "3.更生諮詢針對擬向法院提出更生申請者，提供相關細節的諮詢服務。" }

  def screen(*records, **thresholds)
    capture(described_class.new(thresholds: thresholds), jsonl(*records))
  end

  def verdicts(rows) = rows.to_h { |row| [row.fetch(:text), codes(row).first || "kept"] }

  def units = File.readlines(File.join(ENV["TWP_WORK"], "units.tsv")).drop(1).to_h { |line|
    line.chomp.split("\t").values_at(0, -1)
  }

  def natural(text, unit:, **options) = sentence(text, unit: unit, tokens: prose, **options)

  it "drops a platform account that shares widespread template sentences, not a domain that does the same" do
    farms = %w[p5fm0aw0e.pixnet.net l9od5nl7t.pixnet.net]
    records = farms.flat_map { |unit|
      (1..3).map { |index| natural("#{index}#{template}", unit: unit, kind: "account") }
    }
    records += (1..3).map { |index| natural("#{index}#{template}", unit: "debt.com.tw") }
    rows, = screen(*records, shingle_spread: 3)

    expect(units).to(include("p5fm0aw0e.pixnet.net" => "farm_account", "debt.com.tw" => "kept"))
    expect(rows.select { |row| row[:unit] == "debt.com.tw" }.map { |row| codes(row) }).to(all(eq(["shingle_spread"])))
  end

  it "drops a small unit with two conversion artefacts and keeps one with a single artefact" do
    converted = [
      "然后就是椅子的輔助功能多的話，確實在別的場景下也會減少不適。",
      "坐著出了問題以后再說。"
    ]
    fillers = (1..9).map { |index| "今天是第#{index}天，我們一起去台北車站附近吃午餐。" }
    records = (converted + fillers).map { |text| natural(text, unit: "mkjcij.tw") }
    records += ([converted.first] + fillers).map { |text| natural(text, unit: "cafe.tw") }
    screen(*records)

    expect(units).to(include("mkjcij.tw" => "small_artefact", "cafe.tw" => "kept"))
  end

  it "counts rejected sentences toward the artefact rate of their unit" do
    converted = [
      "然后就是椅子的輔助功能多的話，確實在別的場景下也會減少不適。",
      "坐著出了問題以后再說。"
    ]
    records = converted.map { |text| sentence(text, unit: "mkjcij.tw", ok: false) }
    records += (1..9).map { |index|
      natural("今天是第#{index}天，我們一起去台北車站附近吃午餐。", unit: "mkjcij.tw")
    }
    rows, = screen(*records)

    expect(units).to(include("mkjcij.tw" => "small_artefact"))
    expect(rows.count { |row| row[:ok] }).to(eq(0))
  end

  it "drops a gibberish sentence and a unit made of them" do
    gibberish = %w[常 加 是 媽 良 說 益 中 聲 們 口 事 驚 嚴 我 聲 得 近 標 雖 有]
    blog = (1..20).map { |index|
      natural("如果你今天有空，我們一起去台北車站附近吃午餐吧#{index}", unit: "real.pixnet.net")
    }
    blog <<
      sentence(
        "常加是媽良說益中聲們口事驚嚴我聲得近標雖有",
        unit: "real.pixnet.net",
        tokens: [gibberish]
      )
    farm = (1..3).map { |index|
      sentence(
        "常加是媽良說益中聲們口事驚嚴我聲#{index}",
        unit: "a8206a95.pixnet.net",
        tokens: [gibberish]
      )
    }
    rows, = screen(*blog, *farm)

    expect(verdicts(rows)).to(include("常加是媽良說益中聲們口事驚嚴我聲得近標雖有" => "gibberish"))
    expect(units).to(include("real.pixnet.net" => "kept", "a8206a95.pixnet.net" => "gibberish_unit"))
  end

  it "drops an all-digit .tw domain before any other rule" do
    rows, = screen(natural("從救助申請人家中出來以后，大家心情都很沉重。", unit: "848149.tw"))

    expect(codes(rows.first)).to(eq(["all_digit"]))
  end

  it "counts withheld sentences in the unit's statistics and drops them before any other rule" do
    spam = (1..3).map { |index|
      natural("線上賭場娛樂城第#{index}名推薦", unit: "casino.tw", withheld: index == 3)
    }
    prose = (1..10).map { |index|
      natural("今天是第#{index}天，我們一起去台北車站附近吃午餐。", unit: "casino.tw")
    }
    diluted = (1..3).map { |index| natural("線上賭場娛樂城第#{index}名推薦", unit: "cafe.tw") }
    diluted += (1..60).map { |index|
      natural("今天是第#{index}天，我們去吃午餐。", unit: "cafe.tw", withheld: true)
    }
    rows, = screen(*spam, *prose, *diluted)

    expect(units).to(include("casino.tw" => "spam_unit", "cafe.tw" => "kept"))
    expect(rows.select { |row| row[:unit] == "casino.tw" }.map { |row| codes(row).first }.tally).to(
      eq("spam_unit" => 12, "withheld" => 1)
    )
    expect(rows.select { |row| row[:unit] == "cafe.tw" }.map { |row| codes(row).first }.tally).to(
      eq("spam_lexicon" => 3, "withheld" => 60)
    )
  end

  it "removes rejected records under --drop and flags them otherwise" do
    records = [
      natural("今天我們一起去台北車站附近吃午餐。", unit: "a.tw"),
      sentence("这个政策有没有经过评估", unit: "a.tw", ok: false)
    ]
    flagged, counts = screen(*records)
    dropped, = capture(described_class.new(drop: true), jsonl(*records))

    expect(flagged.length).to(eq(2))
    expect(dropped.map { |row| row[:ok] }).to(eq([true]))
    expect(counts).to(include(kept: 1, units: 1))
  end

  it "drops listed boilerplate sentences one by one without judging their unit by them" do
    lines = (1..5).map { |index|
      natural("沒有留言：張貼留言", unit: "blog#{index}.blogspot.tw", kind: "account")
    }
    prose = natural("今天我們一起去台北車站附近吃午餐。", unit: "blog1.blogspot.tw", kind: "account")
    rows, counts = screen(*lines, prose)

    expect(rows.select { |row| row[:text] == "沒有留言：張貼留言" }.map { |row| codes(row) }).to(
      all(eq(["boilerplate"]))
    )
    expect(units.values.uniq).to(eq(["kept"]))
    expect(counts).to(include(boilerplate: 5, kept: 1))
  end

  it "raises when its shingle table cannot be built" do
    allow(TWPipeline::Sorting).to(receive(:tally).and_raise(TWPipeline::Error, "sort pipeline failed"))

    expect { screen(natural("今天我們一起去台北車站附近吃午餐吧", unit: "a.tw")) }.to(
      raise_error(TWPipeline::Error, /sort pipeline failed/)
    )
  end
end
