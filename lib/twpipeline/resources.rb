# frozen_string_literal: true

require "etc"

module TWPipeline
  Resources = Data.define(:cores, :memory_bytes) do
    UNITS = {"K" => 1024, "M" => 1024 ** 2, "G" => 1024 ** 3, "T" => 1024 ** 4}.freeze
    DEFAULT_SHARE = 0.5

    def memory = format_bytes(memory_bytes)

    def sort_buffer = format_bytes((memory_bytes * 0.8).to_i)

    def memory_per_worker_bytes = memory_bytes / [cores, 1].max

    def to_h = {cores: cores, memory_bytes: memory_bytes, memory: memory}

    def to_s = "#{cores} cores, #{memory} usable"

    private

    def format_bytes(bytes)
      unit, factor = UNITS.to_a.reverse.find { |_, value| bytes >= value } || ["K", 1024]
      "#{(bytes / factor.to_f).round}#{unit}"
    end

    class << self
      def detect(cores: nil, memory: nil)
        new(
          cores: (cores || ENV["TWP_CORES"] || Etc.nprocessors).to_i.clamp(1, 1024),
          memory_bytes: parse(memory || ENV["TWP_MEMORY"]) || (total_memory * DEFAULT_SHARE).to_i
        )
      end

      def ask(io: $stderr, input: $stdin)
        suggested = detect
        io.print("cores [#{suggested.cores}]: ")
        cores = input.gets.to_s.strip
        io.print("usable memory [#{suggested.memory}]: ")
        memory = input.gets.to_s.strip

        detect(cores: cores.empty? ? nil : cores, memory: memory.empty? ? nil : memory)
      end

      def parse(value)
        return nil if value.nil? || value.to_s.strip.empty?
        return value if value.is_a?(Integer)

        match = value.to_s.strip.upcase.match(/\A(\d+(?:\.\d+)?)\s*([KMGT])?B?\z/)
        raise Error, "cannot parse memory size: #{value}" if match.nil?

        (match[1].to_f * UNITS.fetch(match[2], 1)).to_i
      end

      def total_memory
        @total_memory ||= if RUBY_PLATFORM.include?("darwin")
          `sysctl -n hw.memsize`.to_i
        else
          File.read("/proc/meminfo")[/MemTotal:\s+(\d+) kB/, 1].to_i * 1024
        end
      end
    end
  end
end
