# frozen_string_literal: true

module Crawl
  Document = Data.define(:id, :url, :sentences, :unit, :kind, :registers)

  SHARED = %w[
    我們週末騎腳踏車去河濱公園看夕陽。
    颱風過後大家一起整理社區的公園。
    早上在便利商店買了熱咖啡跟三明治。
    下班以後跟同事去夜市吃滷肉飯。
    捷運新路線開通以後上班方便多了。
  ]
    .freeze

  FARM = %w[
    限時優惠活動今天開始歡迎大家踴躍參加。
    專業團隊提供最好的服務品質值得信賴。
    立即加入會員就能享受更多會員專屬好康。
  ]
    .freeze

  NEWS = %w[記者 市長 老師 鄰居 店長 同學]
    .product(
      %w[今天 昨天 明天],
      %w[臺北車站 高雄港口 臺中公園 新竹園區],
      %w[報導颱風消息。 討論停車位規定。 介紹捷運新路線。]
    )
    .map { |who, day, place, what| "#{who}#{day}在#{place}#{what}" }
    .each_slice(3)
    .with_index
    .map { |slice, index| slice[index % 3] }
    .first(66)
    .freeze

  VOCABULARY = <<~WORDS
    大家 下班 以後 機車 夜市 便當 今天 天氣 非常 我們 一起 出門 公園 散步 聊天 颱風 明天 臺北 小心 朋友
    週末 東西 學校 午餐 好吃 點擊 關閉 按鈕 離開 捷運 附近 便利商店 方便 老師 起床 同學 覺得 有趣 市政府 公告
    停車位 規定 每天 準時 記者 高雄 報導 最新 消息 小吃 腳踏車 回家 河濱 夕陽 過後 整理 社區 早上 咖啡 三明治
    同事 滷肉飯 路線 開通 上班 優惠 活動 開始 歡迎 參加 專業 團隊 提供 服務 品質 值得 信賴 立即 加入 會員
    享受 專屬 好康 市長 鄰居 店長 昨天 車站 港口 臺中 新竹 園區 討論 介紹 早餐 老闆 市場 買菜 新開 一間
    規劃 假日 旅行 照片 分享 心得 晚餐 餐廳 民國 五年 這個
  WORDS
    .split
    .uniq
    .freeze

  def self.documents
    taiwan = "https://www.taipeidaily.com.tw/news"
    [
      document(
        "hplt-01",
        "#{taiwan}/1",
        "taipeidaily.com.tw",
        %w[
          大家下班以後騎機車去夜市吃便當。
          今天的天氣非常好我們一起出門。
          我們今天去公園散步聊天。
          好。
        ]
      ),
      document(
        "hplt-02",
        "#{taiwan}/2",
        "taipeidaily.com.tw",
        %w[今天的天氣非常好我們一起出門。 颱風明天會經過高雄大家要小心。],
        MT: 0.35
      ),
      document(
        "hplt-03",
        "#{taiwan}/3",
        "taipeidaily.com.tw",
        %w[
          朋友週末一起去夜市吃東西。
          这个政策有没有经过评估。
          學校的午餐便當非常好吃。
        ]
      ),
      document(
        "hplt-04",
        "#{taiwan}/4",
        "taipeidaily.com.tw",
        %w[
          乒乓球拍子掉進水溝裡被沖走了。
          請點擊右方關閉按鈕離開。
          捷運站附近的便利商店很方便。
        ]
      ),
      document(
        "hplt-05",
        "#{taiwan}/5",
        "taipeidaily.com.tw",
        %w[
          大家下班以後騎機車去夜市吃便當。
          今天的天氣非常好我們一起出門。
          我們今天去公園散步聊天。
          好。
        ]
      ),
      document(
        "hplt-06",
        "#{taiwan}/6",
        "taipeidaily.com.tw",
        %w[這篇文章是機器翻譯出來的內容。],
        MT: 0.5
      ),
      document(
        "hplt-07",
        "https://www.city.gov.tw/news/7",
        "city.gov.tw",
        %w[老師說明天要早一點起床。 同學們都覺得這本書很有趣。]
      ),
      document(
        "hplt-08",
        "https://www.city.gov.tw/news/8",
        "city.gov.tw",
        %w[
          市政府公告新的停車位規定。
          臺北的捷運每天都很準時。
          捷運在民國一〇五年開通。
          老師說𪚥這個字很少見。
        ]
      ),
      document(
        "hplt-09",
        "https://tw.news.yahoo.com/9.html",
        "tw.yahoo.com",
        %w[記者在高雄報導颱風最新消息。 大家出門騎機車要小心。]
      ),
      document(
        "hplt-10",
        "https://tw.news.yahoo.com/10.html",
        "tw.yahoo.com",
        %w[週末到夜市吃小吃再騎機車回家。],
        IP: 0.8
      ),
      document("hplt-11", "https://www.example.com/zh/11", nil, %w[大家下班以後騎機車去夜市吃便當。]),
      document("hplt-12", "https://feed.pixnet.net/12", nil, %w[大家下班以後騎機車去夜市吃便當。]),
      document(
        "hplt-13",
        "https://us.news.yahoo.com/13.html",
        nil,
        %w[大家下班以後騎機車去夜市吃便當。]
      ),
      document("hplt-14", "https://news.example.cn/14", nil, %w[大家下班以后骑机车去夜市吃便当。]),
      document(
        "hplt-15",
        "https://alice.pixnet.net/blog/post/15",
        "alice.pixnet.net",
        SHARED.first(3) + %w[假日規劃旅行的心得分享給大家。],
        kind: "account"
      ),
      document(
        "hplt-16",
        "https://alice.pixnet.net/blog/post/16",
        "alice.pixnet.net",
        SHARED.last(2) + %w[晚餐在餐廳吃了便當。],
        kind: "account"
      ),
      document(
        "hplt-17",
        "https://bob.pixnet.net/blog/post/17",
        "bob.pixnet.net",
        SHARED + %w[早上在捷運站附近吃早餐。],
        kind: "account"
      ),
      *(1..3).map { |index|
        document(
          "hplt-#{17 + index}",
          "https://blog.xuite.net/farmer#{index}/blog/#{index}",
          "xuite.net/farmer#{index}",
          FARM + ["第#{index}位會員騎機車去夜市。"],
          kind: "account"
        )
      },
      *NEWS.each_slice(22).with_index(21).map { |sentences, index|
        document("hplt-#{index}", "https://www.dailynews.com.tw/article/#{index}", "dailynews.com.tw", sentences)
      },
      document(
        "hplt-24",
        "https://www.copycat.org.tw/post/24",
        "copycat.org.tw",
        NEWS.values_at(0, 7, 15, 30, 44) +
          %w[
            假日規劃旅行的照片分享在社區。
            早上去市場買菜再搭捷運回家。
            老闆新開一間便當店。
          ]
      ),
      document(
        "hplt-25",
        "https://12345.tw/home/25",
        "12345.tw",
        %w[我們家附近新開了一間便當店。 老闆每天早上都會親自去市場買菜。]
      ),
      document(
        "hplt-26",
        "https://www.artefact.org.tw/p/26",
        "artefact.org.tw",
        %w[
          隻要大家一起參加活動就好。
          不隻是機車還有腳踏車。
          今天早上去市場買菜。
          明天要去臺中旅行。
          假日在公園散步。
        ]
      ),
      document(
        "hplt-27",
        "https://www.artefact.org.tw/p/27",
        "artefact.org.tw",
        %w[
          晚餐在夜市吃滷肉飯。
          週末跟朋友去高雄。
          每天搭捷運去上班。
          早上喝了一杯咖啡。
          老師分享旅行照片。
        ]
      ),
      document(
        "hplt-28",
        "https://www.promo.com.tw/28",
        "promo.com.tw",
        FARM + %w[店長每天騎機車去市場買菜。]
      )
    ]
  end

  def self.document(id, url, unit, sentences, kind: "domain", **registers)
    Document.new(id: id, url: url, sentences: sentences, unit: unit, kind: unit && kind, registers: registers)
  end

  def self.hplt(document)
    {
      f: "crawl/#{document.id}.warc.gz",
      u: document.url,
      crawl_id: "cc13",
      lang: ["cmn_Hant", "cmn_Hans"],
      prob: [0.97, 0.03],
      doc_scores: [7.5, 8.0],
      "web-register": {MT: 0.0, LY: 0.0, SP: 0.0, ID: 0.0, NA: 0.6, HI: 0.0, IN: 0.2, OP: 0.1, IP: 0.1}.merge(
        document.registers
      ),
      text: document.sentences.join,
      id: document.id
    }
  end

  def self.write(path)
    File.write(path, documents.map { |document| "#{JSON.generate(hplt(document))}\n" }.join)
    path
  end

  def self.costs = VOCABULARY.each_with_index.to_h { |word, index| [word, 2.0 + Math.sqrt(PRIMES.fetch(index)) / 10] }

  PRIMES = (2..2000).select { |number| (2..Integer.sqrt(number)).none? { |divisor| (number % divisor).zero? } }.freeze

  def self.model(path)
    File.write(
      path,
      JSON.generate(words: VOCABULARY.sort, cost: costs, char_cost: {}, unseen_word: 3.5, unseen_char: 4.0, max_word: 8)
    )
    path
  end
end
