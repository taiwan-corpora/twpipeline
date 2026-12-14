# frozen_string_literal: true

RSpec.describe TWPipeline::Sources::HPLT do
  subject(:source) { described_class.new }

  def unit(url) = source.unit_of(url)&.then { |found| [found.name, found.kind, found.gate] }

  describe "#unit_of" do
    it "takes the registrable domain of a .tw host as its unit" do
      expect(unit("https://www.news.ntu.edu.tw/a")).to(eq(%w[ntu.edu.tw domain tld]))
      expect(unit("https://shop.example.com.tw/a")).to(eq(%w[example.com.tw domain tld]))
    end

    it "admits the .台灣 domain in either spelling" do
      expect(unit("https://example.xn--kpry57d/a")).to(eq(%w[example.xn--kpry57d domain tld]))
      expect(unit("https://例子.台灣/a")).to(eq(%w[例子.台灣 domain tld]))
    end

    it "keeps url.tw as one unit, as the ICANN section of the public suffix list has it" do
      expect(unit("http://alicehome.remex.url.tw/")).to(eq(%w[url.tw domain tld]))
    end

    it "counts blogspot.tw per blog" do
      expect(unit("https://0800885988.blogspot.tw/2019/01/post.html")).to(eq(%w[0800885988.blogspot.tw account tld]))
    end

    it "counts pixnet per blog and skips its service hosts" do
      expect(unit("http://a30046a.pixnet.net/blog/post/1")).to(eq(%w[a30046a.pixnet.net account platform]))
      expect(unit("https://panel.pixnet.net/x")).to(be_nil)
      expect(unit("https://pixnet.net/")).to(be_nil)
    end

    it "counts xuite, udn and yam blogs per user path" do
      expect(unit("https://blog.xuite.net/AllenBaileyfe/blog/1")).to(eq(%w[xuite.net/allenbaileyfe account platform]))
      expect(unit("https://m.xuite.net/blog/allenbaileyfe/blog/1")).to(eq(%w[xuite.net/allenbaileyfe account platform]))
      expect(unit("https://classic-blog.udn.com/writer/1")).to(eq(%w[blog.udn.com/writer account platform]))
      expect(unit("https://blog.yam.com/writer/article/1")).to(eq(%w[blog.yam.com/writer account platform]))
      expect(unit("https://a47ha7kr.tian.yam.com/posts/1")).to(eq(%w[a47ha7kr.tian.yam.com account platform]))
      expect(unit("https://udn.com/news/story/1")).to(eq(%w[udn.com domain platform]))
    end

    it "takes only the tw. hosts of yahoo.com, as one unit" do
      expect(unit("https://tw.news.yahoo.com/a")).to(eq(%w[tw.yahoo.com domain platform]))
      expect(unit("https://news.yahoo.com/a")).to(be_nil)
    end

    it "leaves out domains outside Taiwan and the platform list" do
      expect(unit("https://news.example.cn/a")).to(be_nil)
      expect(unit("https://example.com/a")).to(be_nil)
      expect(unit("not a url")).to(be_nil)
    end
  end

  describe "#url_of" do
    it "reads the URL near the start of the line and unescapes it" do
      line = JSON.generate(u: "https://a.tw/q?x=\"1\"", text: "長文")

      expect(source.url_of(line)).to(eq("https://a.tw/q?x=\"1\""))
    end
  end

  describe "#build" do
    it "records the unit and the nine register probabilities, missing labels as zero" do
      line = JSON.generate(u: "https://a.tw/1", id: "x", text: "t", "web-register": {MT: 0.1, LY: 0.7, IP: nil})
      record = source.build(line, source.unit_of("https://a.tw/1"))

      expect(record).to(include(unit: "a.tw", kind: "domain", gate: "tld", register: "LY"))
      expect(record.fetch(:registers)).to(include("MT" => 0.1, "LY" => 0.7, "IP" => 0.0, "NA" => 0.0))
    end
  end

  describe ".open" do
    it "raises when the decompressor fails" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "cut.jsonl.zst")
        File.binwrite(path, "\x28\xB5\x2F\xFD not a frame".b)

        expect { described_class.open(path) { |io| io.read } }.to(raise_error(TWPipeline::Error, /zstd failed/))
      end
    end
  end

  describe "edge cases" do
    it "gates whole platform domains and their fallbacks" do
      expect(unit("https://www.ptt.cc/bbs/Gossiping/1.html")).to(eq(%w[ptt.cc domain platform]))
      expect(unit("https://www.xuite.net/")).to(eq(%w[xuite.net domain platform]))
      expect(unit("https://blog.xuite.net/")).to(eq(%w[xuite.net domain platform]))
      expect(unit("https://m.xuite.net/blog")).to(eq(%w[xuite.net domain platform]))
      expect(unit("https://www.yam.com/news")).to(eq(%w[yam.com domain platform]))
      expect(unit("https://blog.yam.com/")).to(eq(%w[yam.com domain platform]))
      expect(unit("https://blog.udn.com/")).to(eq(%w[udn.com domain platform]))
    end

    it "decodes a percent-encoded host and keeps an undecodable one" do
      expect(unit("https://%E4%BE%8B%E5%AD%90.%E5%8F%B0%E7%81%A3/a")).to(eq(%w[例子.台灣 domain tld]))
      expect(unit("https://x.%zz.tw/a")).to(eq(%w[%zz.tw domain tld]))
    end

    it "takes the last two labels of a host that is itself a public suffix, and ignores a trailing dot" do
      expect(unit("https://com.tw/")).to(eq(%w[com.tw domain tld]))
      expect(unit("https://a.b.tw./x")).to(eq(%w[b.tw domain tld]))
    end

    it "skips a URL without a host and a line without a URL" do
      expect(unit("https:///path")).to(be_nil)
      expect(unit("https://user@:80/path")).to(be_nil)
      expect(source.url_of(JSON.generate(id: "1", text: "沒有網址"))).to(be_nil)
    end

    it "keeps a URL whose escapes are not valid JSON as it stands" do
      expect(source.url_of("{\"u\":\"https://a.tw/\\q\\x\",\"text\":\"t\"}")).to(eq("https://a.tw/\\q\\x"))
    end

    it "records no register when the labels are missing or empty" do
      line = JSON.generate(u: "https://a.tw/1", id: "x", text: "t", "web-register": {}, doc_scores: ["n/a"])
      record = source.build(line, source.unit_of("https://a.tw/1"))

      expect(record.values_at(:register, :doc_score)).to(eq([nil, nil]))
      expect(record.fetch(:registers).values).to(all(eq(0.0)))
    end
  end
end
