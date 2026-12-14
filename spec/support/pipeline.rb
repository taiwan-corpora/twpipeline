# frozen_string_literal: true

module Pipeline
  def document(text, **extra)
    {
      id: "d1",
      source: "test",
      host: "example.tw",
      unit: "example.tw",
      kind: "domain",
      withheld: false,
      text: text,
      ok: true,
      findings: []
    }.merge(extra)
  end

  def sentence(text, unit:, kind: "domain", ok: true, withheld: false, tokens: nil, id: nil)
    @sentences = (@sentences || 0) + 1
    record = {
      id: id || "s#{@sentences}",
      doc: "d#{@sentences}",
      unit: unit,
      kind: kind,
      text: text,
      ok: ok,
      withheld: withheld,
      findings: []
    }
    tokens ? record.merge(tokens: tokens) : record
  end

  def jsonl(*records) = StringIO.new(records.map { |record| JSON.generate(record) }.join("\n"))

  def capture(stage, input)
    output = StringIO.new
    result = stage.call(input, output)
    [output.string.each_line.map { |line| JSON.parse(line, symbolize_names: true) }, result]
  end

  def codes(record) = record.fetch(:findings, []).map { |finding| finding.fetch(:code) }

  def in_work_directory(&block)
    Dir.mktmpdir do |directory|
      saved = ENV["TWP_WORK"]
      ENV["TWP_WORK"] = directory
      block.call(directory)
    ensure
      ENV["TWP_WORK"] = saved
    end
  end
end
