# frozen_string_literal: true

require "uri"

module TWPipeline
  module Sources
    class HPLT
      EXCLUDED_TLDS = %w[cn hk mo sg my].to_set.freeze
      TAIWAN_TLD = "tw"
      TAIWAN_LANG = /\Azh-(?:TW|Hant-TW)\b/i
      URL_HEAD = 4096
      URL = /"u":"([^"]*)"/n
      HTML_LANG = /"html_lang":\[([^\]]*)\]/n
      REGISTERS = %w[MT LY SP ID NA HI IN OP IP].freeze

      Decision = Data.define(:keep, :gate, :host)

      def initialize(allowlist: Set.new)
        @allowlist = allowlist
      end

      def each_record(io)
        return to_enum(:each_record, io) unless block_given?

        io.each_line do |line|
          decision = decide(line)
          next if decision.gate == :excluded

          yield build(line, decision) if decision.keep || decision.gate == :residue
        end
      end

      def decide(line)
        host = host_of(line)
        return Decision.new(keep: false, gate: :excluded, host: host) if host.nil?

        labels = host.split(".")
        tld = labels.last
        return Decision.new(keep: false, gate: :excluded, host: host) if EXCLUDED_TLDS.include?(tld)
        return Decision.new(keep: true, gate: :tld, host: host) if tld == TAIWAN_TLD
        return Decision.new(keep: true, gate: :allowlist, host: host) if @allowlist.include?(host)
        return Decision.new(keep: true, gate: :html_lang, host: host) if taiwan_lang?(line)

        Decision.new(keep: false, gate: :residue, host: host)
      end

      def host_of(line)
        url = probe(line, URL_HEAD)[URL, 1] || line[URL, 1]
        return nil if url.nil?

        URI.parse(url).host&.downcase&.delete_prefix("www.")
      rescue URI::InvalidURIError
        url[%r{\Ahttps?://([^/:?#]+)}i, 1]&.downcase&.delete_prefix("www.")
      end

      def probe(line, size) = line.byteslice(0, size).force_encoding(Encoding::BINARY)

      def taiwan_lang?(line)
        captured = line[HTML_LANG, 1]
        return false if captured.nil?

        captured.scan(/"([^"]*)"/).flatten.any? { |tag| tag.match?(TAIWAN_LANG) }
      end

      def build(line, decision)
        document = Jsonl.parse(line.dup.force_encoding(Encoding::UTF_8).scrub)
        {
          id: document[:id],
          source: "hplt",
          url: document[:u],
          host: decision.host,
          gate: decision.gate.to_s,
          keep: decision.keep,
          crawl: document[:crawl_id],
          html_lang: document[:html_lang],
          lang: Array(document[:lang]).first,
          lang_prob: Array(document[:prob]).first,
          doc_score: score(document),
          register: register(document),
          text: document[:text].to_s,
          ok: true,
          findings: []
        }
      end

      def score(document)
        scores = Array(document[:doc_scores]).grep(Numeric)
        scores.empty? ? nil : (scores.sum / scores.length.to_f).round(2)
      end

      def register(document)
        labels = document[:"web-register"]
        return nil unless labels.is_a?(Hash)

        labels.max_by { |_, value| value.to_f }&.first&.to_s
      end

      class << self
        def open(path, &block)
          command = path.to_s.end_with?(".zst") ? ["zstd", "-dc", "-T0", path.to_s] : ["cat", path.to_s]
          IO.popen(command, "rb") { |io| block.call(io) }
        end

        def allowlist(path)
          return Set.new if path.nil? || !Pathname(path).exist?

          Pathname(path).each_line.map { |line| line.strip.downcase }.reject(&:empty?).to_set
        end
      end
    end
  end
end
