# frozen_string_literal: true

module TWPipeline
  class Stage
    REGISTRY = {}
    THRESHOLDS = {}.freeze
    GROUP_BYTES = -> (lines) { lines.sum(&:bytesize) }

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

      def drops? = false

      def thresholds = ordered.map { |stage| stage::THRESHOLDS }.reduce({}, :merge)
    end

    def initialize(policy: TWFilter::Policy.corpus, drop: false, resources: TWPipeline.resources, **options)
      if drop && !self.class.drops?
        raise Error, "#{self.class.slug} keeps rejected records: --drop applies from 09_screen on"
      end

      @policy = policy
      @drop = drop
      @resources = resources
      @options = options
    end

    attr_reader :policy, :resources, :options

    def drop? = @drop

    def call(input, output) = raise NotImplementedError

    private

    def threshold(name) = options.fetch(:thresholds, {}).fetch(name) { self.class::THRESHOLDS.fetch(name) }

    def share(name) = Rational(threshold(name).to_s)

    def rewound(input, &block)
      if input.respond_to?(:stat) && input.stat.file?
        return block.call(
          lambda { |&pass|
            input.rewind
            pass.call(input)
          }
        )
      end

      Tempfile.create("twpipeline", TWPipeline.work.join("tmp").tap(&:mkpath)) do |file|
        IO.copy_stream(input, file)
        block.call(
          lambda { |&pass|
            file.rewind
            pass.call(file)
          }
        )
      end
    end

    def each_group_batch(io, field = "unit", &block)
      pattern = /"#{field}":("(?:[^"\\]|\\.)*")/
      groups = Enumerator.new do |yielder|
        current = nil
        lines = []
        io.each_line do |line|
          key = line[pattern, 1]
          if key != current && lines.any?
            yielder << lines
            lines = []
          end

          current = key
          lines << line
        end

        yielder << lines if lines.any?
      end

      Parallel.batches(groups, size: GROUP_BYTES, &block)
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
      record && Jsonl.dump(record)
    end

    def transform(record) = raise NotImplementedError
  end
end
