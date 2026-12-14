# frozen_string_literal: true

require "optparse"

module TWPipeline
  class CLI
    COMMANDS = %w[run check stages resources provenance].freeze

    def self.call(argv) = new(argv).call

    def initialize(argv)
      @argv = argv.dup
      @options = {}
    end

    def call
      parser.parse!(@argv, into: parsed = {})
      @options = parsed.transform_keys { |key| key.to_s.tr("-", "_").to_sym }
      TWPipeline.resources = resources
      TWPipeline.warm_up

      case @argv.shift
      in nil
        abort(parser.to_s)
      in "run"
        run
      in "check"
        check
      in "stages"
        stages
      in "resources"
        $stdout.puts(resources.to_s)
      in "provenance"
        $stdout.puts(Jsonl.dump(provenance))
      in name
        stage(name)
      end

      0
    rescue Error, TWFilter::Error, OptionParser::ParseError => error
      warn("twpipeline: #{error.message}")
      1
    end

    private

    def resources
      @resources ||= @options[:ask] ? Resources.ask : Resources.detect(
        cores: @options[:cores],
        memory: @options[:memory]
      )
    end

    def parser
      @parser ||= OptionParser.new do |parser|
        parser.program_name = "twpipeline"
        parser.version = VERSION
        parser.banner = <<~USAGE
          usage: twpipeline [options] <command|stage>

          commands: #{COMMANDS.join(", ")}
          stages:   #{Stage.ordered.map(&:slug).join(", ")}
        USAGE
        parser.on("--cores N", Integer)
        parser.on("--memory SIZE", String)
        parser.on("--ask", "prompt for cores and memory")
        parser.on("--source NAME", String)
        parser.on("--input PATH", String)
        parser.on("--threshold NAME=VALUE", String, "override a measured threshold (repeatable)") do |value|
          (@thresholds ||= {}).merge!(threshold(value))
        end

        parser.on("--block N", Integer)
        parser.on("--block-tolerance SHARE", Float)
        parser.on("--group FIELD", String)
        parser.on("--vocabulary PATH", String)
        parser.on("--vocabulary-sha256 HEX", String)
        parser.on("--model PATH", String)
        parser.on("--out PATH", String)
        parser.on("--orders LIST", Array)
        parser.on("--unit NAME", %w[token char])
        parser.on("--floor N", Integer)
        parser.on("--once-per FIELD", String)
        parser.on("--policy NAME", %w[corpus publishable permissive])
        parser.on("--evidence-dominance RATIO", Float)
        parser.on("--drop", "remove rejected records (09_screen and later)")
        parser.on("--from STAGE", String)
        parser.on("--to STAGE", String)
        parser.on("--quiet")
      end
    end

    def threshold(value)
      name, number = value.split("=", 2)
      key = name.to_s.tr("-", "_").to_sym
      known = Stage.thresholds
      raise Error, "unknown threshold: #{name} (known: #{known.keys.join(", ")})" unless known.key?(key)
      raise Error, "threshold #{name} needs a number" unless number&.match?(/\A\d+(?:\.\d+)?\z/)

      {key => number.include?(".") ? number.to_f : number.to_i}
    end

    def policy
      preset = TWFilter::Policy.public_send(@options.fetch(:policy, "corpus"))
      preset.with(evidence_dominance: @options.fetch(:evidence_dominance, preset.evidence_dominance))
    rescue ArgumentError => error
      raise Error, error.message
    end

    def provenance
      thresholds = (@thresholds || {}).merge(@options.slice(:block_tolerance))
      TWPipeline.provenance(
        vocabulary: @options[:vocabulary],
        model: @options[:model],
        preset: @options.fetch(:policy, "corpus"),
        policy: policy,
        settings: TWPipeline.settings(
          **@options.slice(:block, :group, :orders, :floor, :unit, :once_per),
          thresholds: thresholds
        )
      )
    end

    def settings
      @options
        .slice(
          *%i[
            source
            input
            block
            block_tolerance
            group
            vocabulary
            vocabulary_sha256
            model
            out
            orders
            unit
            floor
            once_per
          ]
        )
        .merge(thresholds: @thresholds || {})
    end

    def build(klass, drop: @options.fetch(:drop, false))
      klass.new(policy: policy, drop: drop, resources: resources, **settings)
    end

    def stage(name)
      klass = Stage.lookup(name)
      report(klass.slug) { build(klass).call($stdin, $stdout) }
    end

    def stages
      Stage.ordered.each { |klass| $stdout.puts(format("%-14s %s", klass.slug, klass.name)) }
    end

    def selection
      list = Stage.ordered
      first = @options[:from] ? Stage.lookup(@options[:from]).order : list.first.order
      last = @options[:to] ? Stage.lookup(@options[:to]).order : list.last.order
      list.select { |klass| klass.order.between?(first, last) }
    end

    def run
      directory = Pathname(@options.fetch(:out, TWPipeline.work.join("run"))).tap(&:mkpath)
      previous = nil

      selection.each do |klass|
        target = directory.join("#{klass.slug}.jsonl")
        partial = directory.join("#{klass.slug}.jsonl.partial")
        stage = build(klass, drop: @options.fetch(:drop, false) && klass.drops?)
        report(klass.slug, out: target.to_s) do
          result = open_input(previous) { |input| partial.open("w") { |output| write(stage, input, output) } }
          verify(partial)
          result
        end

        partial.rename(target)
        previous = target
      end
    end

    def write(stage, input, output)
      counted = Written.new(output)
      result = stage.call(input, counted)
      output.flush
      @written = counted.bytes
      result
    end

    def verify(path)
      return if path.size == @written

      raise Error, "#{path} holds #{path.size} bytes, the stage wrote #{@written}"
    end

    def open_input(path, &block)
      path.nil? ? block.call($stdin) : path.open(&block)
    end

    def check
      $stdin.each_line do |line|
        text = line.strip
        next if text.empty?

        report = TWFilter.examine(TWFilter.normalize(text), policy: policy)
        $stdout.puts(Jsonl.dump(report.to_h))
      end
    end

    def report(label, **facts)
      sample = Bench.measure(label, **facts) { yield }
      warn(Jsonl.dump(sample.to_h)) unless @options[:quiet]
      sample
    end

    class Written
      attr_reader :bytes

      def initialize(io)
        @io = io
        @bytes = 0
      end

      def puts(line)
        text = line.to_s
        @bytes += text.bytesize + (text.end_with?("\n") ? 0 : 1)
        @io.puts(text)
      end
    end
  end
end
