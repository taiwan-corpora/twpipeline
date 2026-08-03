# frozen_string_literal: true

RSpec.describe TWPipeline::Sources::HPLT do
  def source(allowlist: Set.new) = described_class.new(allowlist: allowlist)

  def line(url:, html_lang: nil)
    document = {u: url, id: "x", text: "text"}
    document[:html_lang] = html_lang if html_lang
    JSON.generate(document)
  end

  describe "#decide" do
    it "keeps a Taiwan TLD through the tld gate" do
      decision = source.decide(line(url: "https://www.example.com.tw/page"))

      expect(decision.keep).to(be(true))
      expect(decision.gate).to(eq(:tld))
      expect(decision.host).to(eq("example.com.tw"))
    end

    it "excludes the regional TLDs unconditionally" do
      %w[cn hk mo sg my].each do |tld|
        decision = source.decide(line(url: "https://news.example.#{tld}/a", html_lang: ["zh-TW"]))

        expect(decision.keep).to(be(false))
        expect(decision.gate).to(eq(:excluded))
      end
    end

    it "admits a generic TLD by html_lang" do
      decision = source.decide(line(url: "https://example.com/a", html_lang: ["zh-TW"]))

      expect(decision.keep).to(be(true))
      expect(decision.gate).to(eq(:html_lang))
    end

    it "accepts the zh-Hant-TW variant case-insensitively" do
      expect(source.decide(line(url: "https://example.com/a", html_lang: ["ZH-HANT-TW"])).keep).to(be(true))
    end

    it "does not treat plain zh as Taiwanese" do
      decision = source.decide(line(url: "https://example.com/a", html_lang: %w[zh zh-Hans]))

      expect(decision.keep).to(be(false))
      expect(decision.gate).to(eq(:residue))
    end

    it "admits a curated host through the allowlist gate" do
      decision = source(allowlist: Set["example.com"]).decide(line(url: "https://www.example.com/a"))

      expect(decision.keep).to(be(true))
      expect(decision.gate).to(eq(:allowlist))
    end

    it "falls back to a prefix match on an unparseable URL" do
      expect(source.decide(line(url: "https://tw.example.com.tw/a b c")).host).to(eq("tw.example.com.tw"))
    end
  end

  describe "#each_record" do
    it "skips excluded hosts and labels residue" do
      io = StringIO.new(
        [
          line(url: "https://a.tw/1"),
          line(url: "https://b.cn/2"),
          line(url: "https://c.com/3")
        ].join("\n")
      )

      records = source.each_record(io).to_a

      expect(records.map { |record| record[:gate] }).to(eq(%w[tld residue]))
      expect(records.map { |record| record[:keep] }).to(eq([true, false]))
    end

    it "takes the register as the argmax of the HPLT labels" do
      payload = JSON.generate(
        u: "https://a.tw/1",
        id: "x",
        text: "t",
        "web-register": {MT: 0.1, LY: 0.7, SP: 0.2}
      )

      expect(source.each_record(StringIO.new(payload)).first[:register]).to(eq("LY"))
    end
  end
end
