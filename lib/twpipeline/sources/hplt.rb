# frozen_string_literal: true

require "public_suffix"
require "uri"

module TWPipeline
  module Sources
    class HPLT
      TAIWAN_SUFFIXES = %w[.tw .xn--kpry57d .台灣].freeze
      PLATFORMS = {
        "pixnet.net" => :subdomain,
        "xuite.net" => :xuite,
        "udn.com" => :udn,
        "yam.com" => :yam,
        "yahoo.com" => :yahoo,
        "mobile01.com" => :domain,
        "ptt.cc" => :domain,
        "urcosme.com" => :domain,
        "verywed.com" => :domain,
        "vocus.cc" => :domain,
        "chinatimes.com" => :domain,
        "ettoday.net" => :domain,
        "setn.com" => :domain,
        "storm.mg" => :domain,
        "thenewslens.com" => :domain,
        "nownews.com" => :domain,
        "ctwant.com" => :domain,
        "mirrormedia.mg" => :domain,
        "upmedia.mg" => :domain,
        "twreporter.org" => :domain,
        "techbang.com" => :domain,
        "cool3c.com" => :domain,
        "sportsv.net" => :domain,
        "mashdigi.com" => :domain,
        "peopo.org" => :domain,
        "eslite.com" => :domain
      }.freeze
      PIXNET_SERVICE_HOSTS = %w[pixnet.net feed.pixnet.net panel.pixnet.net m.pixnet.net].to_set.freeze
      UDN_BLOG_HOSTS = %w[blog.udn.com classic-blog.udn.com m.blog.udn.com].to_set.freeze
      REGISTERS = %w[MT LY SP ID NA HI IN OP IP].freeze
      URL_HEAD = 4096
      URL = /"u":"((?:[^"\\]|\\.)*)"/n
      AUTHORITY = %r{\A\s*[a-z][a-z0-9+.\-]*://([^/?#]*)([^?#]*)}i

      Unit = Data.define(:name, :kind, :gate, :domain, :host)

      def initialize
        @domains = {}
      end

      def unit_of(url)
        host, path = split(url)
        return nil if host.nil?

        domain = @domains[host] ||= registrable(host)
        return taiwan_unit(host, domain) if TAIWAN_SUFFIXES.any? { |suffix| domain.end_with?(suffix) }

        rule = PLATFORMS[domain]
        rule && platform_unit(rule, host, domain, path.split("/").reject(&:empty?))
      end

      def url_of(line)
        raw = probe(line)[URL, 1] || line.b[URL, 1]
        return nil if raw.nil?

        url = raw.force_encoding(Encoding::UTF_8).scrub
        url.include?("\\") ? JSON.parse("\"#{url}\"") : url
      rescue JSON::ParserError
        url
      end

      def build(line, unit)
        document = Jsonl.parse(line.dup.force_encoding(Encoding::UTF_8).scrub)
        {
          id: document[:id],
          source: "hplt",
          url: document[:u],
          host: unit.host,
          domain: unit.domain,
          unit: unit.name,
          kind: unit.kind,
          gate: unit.gate,
          crawl: document[:crawl_id],
          lang: Array(document[:lang]).first,
          lang_prob: Array(document[:prob]).first,
          doc_score: score(document),
          register: register(document),
          registers: registers(document),
          text: document[:text].to_s,
          ok: true,
          findings: []
        }
      end

      private

      def probe(line) = line.byteslice(0, URL_HEAD).force_encoding(Encoding::BINARY)

      def split(url)
        match = AUTHORITY.match(url)
        return nil if match.nil?

        host = match[1].rpartition("@").last.split(":", 2).first.to_s.downcase.delete_prefix("www.")
        host.empty? ? nil : [host, match[2]]
      end

      def registrable(host)
        name = host.delete_suffix(".")
        name = decode(name) if name.include?("%")
        name = name.delete_prefix("www.")
        PublicSuffix.domain(name, ignore_private: true) || fallback(name)
      rescue PublicSuffix::Error
        fallback(name)
      end

      def decode(name)
        URI.decode_www_form_component(name)
      rescue ArgumentError
        name
      end

      def fallback(name) = name.split(".").last(2).join(".")

      def taiwan_unit(host, domain)
        if domain == "blogspot.tw" && host != domain
          Unit.new(name: host, kind: "account", gate: "tld", domain: domain, host: host)
        else
          Unit.new(name: domain, kind: "domain", gate: "tld", domain: domain, host: host)
        end
      end

      def platform_unit(rule, host, domain, parts)
        account = -> (name) { Unit.new(name: name, kind: "account", gate: "platform", domain: domain, host: host) }
        whole = -> (name) { Unit.new(name: name, kind: "domain", gate: "platform", domain: domain, host: host) }

        case rule
        in :domain
          whole.(domain)
        in :subdomain
          PIXNET_SERVICE_HOSTS.include?(host) ? nil : account.(host)
        in :xuite
          if host == "blog.xuite.net" && parts.any?
            account.("xuite.net/#{parts[0].downcase}")
          elsif host == "m.xuite.net" && parts.length > 1 && parts[0] == "blog"
            account.("xuite.net/#{parts[1].downcase}")
          else
            whole.(domain)
          end

        in :udn
          UDN_BLOG_HOSTS.include?(host) && parts.any? ? account.("blog.udn.com/#{parts[0].downcase}") : whole.(domain)
        in :yam
          if host.end_with?(".tian.yam.com")
            account.(host)
          elsif host == "blog.yam.com" && parts.any?
            account.("blog.yam.com/#{parts[0].downcase}")
          else
            whole.(domain)
          end

        in :yahoo
          host.start_with?("tw.") ? whole.("tw.yahoo.com") : nil
        end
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

      def registers(document)
        labels = document[:"web-register"]
        labels = {} unless labels.is_a?(Hash)
        REGISTERS.to_h { |label| [label, labels[label.to_sym].to_f] }
      end

      class << self
        def open(path, &block)
          command = path.to_s.end_with?(".zst") ? ["zstd", "-dcq", path.to_s] : ["cat", path.to_s]
          result = IO.popen(command, "rb") { |io| block.call(io) }
          raise Error, "#{command.first} failed on #{path} (#{$CHILD_STATUS})" unless $CHILD_STATUS.success?

          result
        end
      end
    end
  end
end
