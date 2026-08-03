# frozen_string_literal: true

module Pipeline
  def document(text, **extra)
    {
      id: "d1",
      source: "test",
      host: "example.tw",
      gate: "tld",
      text: text,
      ok: true,
      findings: []
    }.merge(extra)
  end

  def jsonl(*records) = StringIO.new(records.map { |record| JSON.generate(record) }.join("\n"))

  def capture(stage, input)
    output = StringIO.new
    result = stage.call(input, output)
    [output.string.each_line.map { |line| JSON.parse(line, symbolize_names: true) }, result]
  end

  def codes(record) = record.fetch(:findings, []).map { |finding| finding.fetch(:code) }
end
