# frozen_string_literal: true

class Recount
  HAN = /\p{Han}+/
  MT_EXCLUDED = 0.4
  MT_WITHHELD = 0.3
  IP_WITHHELD = 0.7
  TOLERANCE = 0.01
  SHINGLE = 12
  RANK = {live: "0", withheld: "1", rejected: "2"}.freeze

  Sentence = Data.define(:id, :doc, :unit, :kind, :text, :ok, :withheld, :tokens, :operator)

  attr_reader :documents, :kept_documents, :sentences, :deduplicated, :screened, :units, :operators

  def initialize(documents, costs:, shingle_spread:)
    @documents = documents
    @costs = costs
    @shingle_spread = shingle_spread
  end

  def call
    @kept_documents = documents.select(&:unit).reject { |document| mt(document) >= MT_EXCLUDED }
    @sentences = kept_documents.flat_map { |document| judged(document) }
    @deduplicated = deduplicate(sentences)
    @screened = screen(deduplicated.map { |sentence| sentence.ok ? tokenized(sentence) : sentence })
    @operators = group(screened)
    self
  end

  def mt(document) = document.registers.fetch(:MT, 0.0)

  def withheld?(document) = mt(document) >= MT_WITHHELD || document.registers.fetch(:IP, 0.0) >= IP_WITHHELD

  def judged(document)
    pieces = TWFilter::Sentences.split(TWFilter.normalize(document.sentences.join), clause: true)
    shaped = pieces.each_with_index.filter_map do |text, index|
      subject = TWFilter::Subject.new(text)
      next if TWFilter::Checks::Shape.call(subject).any?(&:reject?)

      ok = TWFilter.examine(text).ok?
      Sentence.new(
        "#{document.id}##{index}",
        document.id,
        document.unit,
        document.kind,
        text,
        ok,
        withheld?(document),
        nil,
        nil
      )
    end

    rejected = shaped.count { |sentence| !sentence.ok }
    candidates = shaped.select(&:ok)
    evidence = candidates.sum { |sentence| TWFilter::Evidence.count(sentence.text) }
    return shaped if rejected <= TOLERANCE * shaped.length && evidence >= candidates.length / 100.0

    shaped.map { |sentence| sentence.with(ok: false) }
  end

  def rank(sentence)
    return RANK[:rejected] unless sentence.ok

    sentence.withheld ? RANK[:withheld] : RANK[:live]
  end

  def deduplicate(list)
    list
      .group_by { |sentence| [sentence.unit, sentence.text] }
      .map { |_, group| group.min_by { |sentence| [rank(sentence), sentence.doc, sentence.id, sentence.kind] } }
      .map { |sentence| sentence.with(withheld: rank(sentence) == RANK[:withheld]) }
      .sort_by { |sentence| [JSON.generate(sentence.unit), JSON.generate(sentence.text)] }
  end

  def tokenized(sentence) = sentence.with(tokens: sentence.text.scan(HAN).map { |run| best(run) })

  def best(run)
    solutions = segmentations(run)
    cheapest = solutions.map(&:first).min
    winners = solutions.select { |cost, _| (cost - cheapest).abs < 1e-9 }
    raise "ambiguous segmentation of #{run}" unless winners.length == 1

    winners.first.last
  end

  def segmentations(run)
    return [[0.0, []]] if run.empty?

    (1..[run.length, 8].min).flat_map do |length|
      head = run[0, length]
      price = length == 1 ? 4.0 : @costs[head]
      next [] if price.nil?

      segmentations(run[length..]).map { |cost, rest| [price + cost, [head, *rest]] }
    end
  end

  def shingles(text) = text
    .scan(HAN)
    .flat_map { |run| (0..(run.length - SHINGLE)).map { |start| run[start, SHINGLE] } }
    .uniq

  def screen(list)
    spread = Hash.new { |table, key| table[key] = Set.new }
    list.select(&:ok).each { |sentence| shingles(sentence.text).each { |shingle| spread[shingle] << sentence.unit } }
    hot = spread.select { |_, holders| holders.size >= @shingle_spread }.keys.to_set
    artefact = Regexp.union(TWPipeline.data("artefacts.txt").read.split)
    spam = Regexp.union(TWPipeline.data("spam_lexicon.txt").read.split)
    boilerplate = TWPipeline.data("boilerplate.txt").readlines(chomp: true).to_set

    @units = list.group_by(&:unit).to_h do |unit, members|
      passed = members.select(&:ok)
      facts = {
        unit: unit,
        kind: members.first.kind,
        sentences: members.length,
        artefacts: members.count { |sentence| sentence.text.match?(artefact) },
        passed: passed.length,
        widespread: passed.count { |sentence| shingles(sentence.text).any? { |shingle| hot.include?(shingle) } },
        gibberish: passed.count { |sentence| gibberish?(sentence) },
        spam: passed.count { |sentence| sentence.text.match?(spam) }
      }
      [unit, facts.merge(verdict: verdict(facts))]
    end

    list.select do |sentence|
      sentence.ok &&
        !sentence.withheld &&
        units.fetch(sentence.unit)[:verdict] == "kept" &&
        !gibberish?(sentence) &&
        !sentence.text.match?(spam) &&
        !boilerplate.include?(sentence.text) &&
        shingles(sentence.text).none? { |shingle| hot.include?(shingle) }
    end
  end

  def gibberish?(sentence)
    tokens = sentence.tokens.flatten
    tokens.length >= 10 && tokens.count { |token| token.length == 1 } >= 0.9 * tokens.length
  end

  def verdict(facts)
    sentences, artefacts = facts.values_at(:sentences, :artefacts)
    return "all_digit" if facts[:kind] == "domain" && facts[:unit].match?(/\A\d+\.tw\z/)
    return "blocklist" if TWPipeline.data("blocklist.txt").read.split.include?(facts[:unit])
    return "artefact" if sentences >= 200 && artefacts >= 3 && artefacts * 10_000 >= 20 * sentences
    return "small_artefact" if sentences.between?(10, 199) && artefacts >= 2
    return "farm_account" if facts[:kind] == "account" && facts[:widespread] >= 3
    return "gibberish_unit" if facts[:gibberish] >= 3 && facts[:gibberish] >= 0.1 * facts[:passed]
    return "spam_unit" if facts[:spam] >= 3 && facts[:spam] >= 0.05 * facts[:passed]

    "kept"
  end

  def group(list)
    long = list.select { |sentence| sentence.text.length >= 12 }
    size = long.group_by(&:unit).transform_values(&:length)
    shared = Hash.new(0)
    long.group_by(&:text).each_value do |members|
      holders = members.map(&:unit).uniq.sort
      next if holders.length > 50

      holders.combination(2) { |pair| shared[pair] += 1 }
    end

    links = shared.select { |_, count| count >= 5 }
    mutual = links.select { |(a, b), count| count >= 0.1 * [size[a], size[b]].max }
    copies = links.reject { |pair, _| mutual.key?(pair) }.select { |(a, b), count|
      count >= 0.2 * [size[a], size[b]].min
    }

    cluster = size.keys.to_h { |unit| [unit, [unit].to_set] }
    mutual.each_key do |a, b|
      merged = cluster[a] | cluster[b]
      merged.each { |unit| cluster[unit] = merged }
    end

    head = cluster.transform_values(&:min)
    members = cluster.values.uniq.to_h { |set| [set.min, set] }
    weight = members.transform_values { |set| set.sum { |unit| size[unit] } }
    rank = -> (name) { [weight[name], name.codepoints.map(&:-@)] }
    flows = Hash.new { |table, key| table[key] = Hash.new(0) }
    copies.each do |(a, b), count|
      copier, source = [a, b].sort_by { |unit| [size[unit], unit] }
      flows[head[copier]][head[source]] += count unless head[copier] == head[source]
    end

    parent = flows
      .to_h do |from, targets|
        larger = targets.select { |to, _| (rank.(to) <=> rank.(from)) == 1 }
        [from, larger.max_by { |to, count| [count, rank.(to)] }&.first]
      end
      .compact

    top = -> (name) { parent.key?(name) ? top.(parent[name]) : name }
    trees = members.keys.group_by { |name| top.(name) }
    names = {}
    trees.each do |root, heads|
      all = heads.flat_map { |name| members[name].to_a }
      all.each { |unit| names[unit] = root } if all.length > 1
    end

    @screened = list.map { |sentence| sentence.with(operator: names.fetch(sentence.unit, sentence.unit)) }
    names
  end

  def table(order)
    owners = Hash.new { |hash, key| hash[key] = Set.new }
    screened.each do |sentence|
      sentence.tokens.each { |run| run.each_cons(order) { |gram| owners[gram.join(" ")] << sentence.operator } }
    end

    owners
      .map { |gram, holders| [holders.size, gram] }
      .sort_by { |count, gram| [-count, gram.b] }
      .map { |count, gram| "#{count}\t#{gram}\n" }
      .join
  end

  def summary
    {
      records: screened.length,
      units: screened.map(&:unit).uniq.length,
      operators: screened.map(&:operator).uniq.length,
      tokens: screened.sum { |sentence| sentence.tokens.sum(&:length) }
    }
  end
end
