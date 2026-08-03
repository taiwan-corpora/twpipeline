# frozen_string_literal: true

module TWPipeline
  class Stage
    REGISTRY = {}

    class << self
      def register(slug, order)
        @slug = slug
        @order = order
        REGISTRY[slug] = self
      end

      def slug = @slug

      def order = @order

      def ordered = REGISTRY.values.sort_by(&:order)

      def lookup(name)
        REGISTRY[name] ||
          REGISTRY.values.find { |stage| stage.slug.split("_", 2).last == name } ||
          raise(Error, "unknown stage: #{name} (known: #{REGISTRY.keys.join(", ")})")
      end
    end

    def initialize(policy: TWFilter::Policy.corpus, drop: false, resources: TWPipeline.resources, **options)
      @policy = policy
      @drop = drop
      @resources = resources
      @options = options
    end

    attr_reader :policy, :resources, :options

    def drop? = @drop

    def call(input, output) = raise NotImplementedError

    private

    def reject(record, findings)
      record.merge(ok: false, findings: record.fetch(:findings, []) + findings.map(&:to_h))
    end

    def flag(record, findings)
      return record if findings.empty?

      merged = record.fetch(:findings, []) + findings.map(&:to_h)
      record.merge(ok: record.fetch(:ok, true) && findings.none?(&:reject?), findings: merged)
    end
  end

  class MapStage < Stage
    def call(input, output)
      Parallel.pipe(input, output, workers: resources.cores) { |line| process(line) }
    end

    def process(line)
      stripped = line.strip
      return nil if stripped.empty?

      record = transform(Jsonl.parse(stripped))
      return nil if record.nil? || (drop? && record[:ok] == false)

      Jsonl.dump(record)
    end

    def transform(record) = raise NotImplementedError
  end
end
