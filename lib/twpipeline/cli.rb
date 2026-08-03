# frozen_string_literal: true

require "optparse"

module TWPipeline
  class CLI
    COMMANDS = %w[run check stages resources].freeze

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
      in name
        stage(name)
      end

      0
    rescue Error, TWFilter::Error => error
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
        parser.on("--residue PATH", String)
        parser.on("--allowlist PATH", String)
        parser.on("--vocabulary PATH", String)
        parser.on("--out PATH", String)
        parser.on("--orders LIST", Array)
        parser.on("--unit NAME", %w[token char])
        parser.on("--floor N", Integer)
        parser.on("--parts FIELD", String)
        parser.on("--once-per FIELD", String)
        parser.on("--block N", Integer)
        parser.on("--ubiquity N", Integer)
        parser.on("--host-cap N", Integer)
        parser.on("--group FIELD", String)
        parser.on("--policy NAME", %w[corpus publishable permissive])
        parser.on("--drop", "remove rejected records instead of flagging them")
        parser.on("--from STAGE", String)
        parser.on("--to STAGE", String)
        parser.on("--quiet")
      end
    end

    def policy = TWFilter::Policy.public_send(@options.fetch(:policy, "corpus"))

    def settings = @options.slice(
      *%i[source input residue allowlist vocabulary out orders unit floor parts once_per block group ubiquity host_cap]
    )

    def build(klass) = klass.new(policy: policy, drop: @options.fetch(:drop, false), resources: resources, **settings)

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
        report(klass.slug, out: target.to_s) do
          open_input(previous) { |input| target.open("w") { |output| build(klass).call(input, output) } }
        end

        previous = target
      end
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
  end
end
