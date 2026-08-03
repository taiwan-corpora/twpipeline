# frozen_string_literal: true

module TWPipeline
  module Parallel
    module_function

    def map(items, workers: TWPipeline.resources.cores, &block)
      list = items.to_a
      return list.map(&block) if workers < 2 || list.length < 2

      slices(list, workers)
        .map { |slice| spawn(slice, &block) }
        .map { |pid, reader| collect(pid, reader) }
        .flatten(1)
    end

    def fold(items, workers: TWPipeline.resources.cores, &block)
      list = items.to_a
      return [block.call(list)] if workers < 2 || list.length < 2

      slices(list, workers)
        .map { |slice| spawn([slice], &block) }
        .flat_map { |pid, reader| collect(pid, reader) }
    end

    CHUNK_CAP = 1 << 30
    CHUNK_SHARE = 32
    LINE_CAP = 500_000

    def chunk_bytes(resources = TWPipeline.resources)
      override = TWPipeline::Resources.parse(ENV["TWP_CHUNK_BYTES"])
      override || [resources.memory_bytes / CHUNK_SHARE, CHUNK_CAP].min
    end

    def pipe(input, output, workers: TWPipeline.resources.cores, budget: chunk_bytes, &block)
      read = 0
      written = 0
      bytes = 0
      buffer = []

      flush = lambda do
        map(buffer, workers: workers, &block).each do |row|
          Array(row).each do |line|
            output.puts(line)
            written += 1
          end
        end

        buffer = []
        bytes = 0
      end

      lines = input.respond_to?(:each_line) ? input.each_line : input.each
      lines.each do |line|
        read += 1
        buffer << line
        bytes += line.bytesize
        flush.call if bytes >= budget || buffer.length >= LINE_CAP
      end

      flush.call if buffer.any?
      {read: read, written: written}
    end

    def slices(list, workers)
      size = (list.length / workers.to_f).ceil
      list.each_slice([size, 1].max).to_a
    end

    def spawn(slice, &block)
      reader, writer = IO.pipe
      pid = fork do
        reader.close
        writer.binmode
        writer.write(Marshal.dump(slice.map(&block)))
        writer.close
        exit!(0)
      end

      writer.close
      [pid, reader]
    end

    def collect(pid, reader)
      reader.binmode
      payload = reader.read
      reader.close
      Process.wait(pid)
      Marshal.load(payload)
    end
  end
end
