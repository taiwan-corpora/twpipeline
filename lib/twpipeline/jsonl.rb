# frozen_string_literal: true

require "json"

module TWPipeline
  module Jsonl
    module_function

    def parse(line)
      JSON.parse(line, symbolize_names: true)
    rescue JSON::ParserError => error
      raise Error, "malformed JSONL: #{error.message}"
    end

    def dump(record) = JSON.generate(record)

    def each(io)
      return to_enum(:each, io) unless block_given?

      io.each_line do |line|
        stripped = line.strip
        yield parse(stripped) unless stripped.empty?
      end
    end

    def wrap(text, source: "stdin", index: 0)
      {id: "#{source}:#{index}", source: source, text: text, ok: true, findings: []}
    end
  end
end
