# frozen_string_literal: true

module TWPipeline
  module Parallel
    module_function

    def map(items, workers: TWPipeline.resources.cores, weight: nil, &block)
      list = items.to_a
      return list.map(&block) if workers < 2 || list.length < 2

      slices(list, workers, weight)
        .map { |slice| spawn(slice) { |part| part.map(&block) } }
        .map { |pid, reader| collect(pid, reader) }
        .flatten(1)
    end

    def fold(items, workers: TWPipeline.resources.cores, weight: nil, &block)
      list = items.to_a
      return [block.call(list)] if workers < 2 || list.length < 2

      slices(list, workers, weight)
        .map { |slice| spawn(slice, &block) }
        .map { |pid, reader| collect(pid, reader) }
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

      batches(input.each_line, budget: budget) do |buffer|
        read += buffer.length
        map(buffer, workers: workers, &block).each do |row|
          Array(row).each do |line|
            output.puts(line)
            written += 1
          end
        end
      end

      {read: read, written: written}
    end

    def batches(items, budget: chunk_bytes, size: :bytesize.to_proc)
      buffer = []
      bytes = 0

      items.each do |item|
        buffer << item
        bytes += size.call(item)
        next if bytes < budget && buffer.length < LINE_CAP

        yield buffer
        buffer = []
        bytes = 0
      end

      yield buffer if buffer.any?
    end

    def slices(list, workers, weight = nil)
      if weight.nil?
        size = (list.length / workers.to_f).ceil
        return list.each_slice([size, 1].max).to_a
      end

      share = list.sum(&weight) / workers.to_f
      before = 0
      cut = 1
      list
        .slice_before do |item|
          boundary = cut < workers && before >= cut * share
          cut += 1 while cut < workers && before >= cut * share
          before += weight.call(item)
          boundary
        end
        .to_a
    end

    def spawn(slice, &block)
      reader, writer = IO.pipe
      pid = fork do
        reader.close
        writer.binmode
        payload = begin
          [:ok, block.call(slice)]
        rescue Exception => error
          [:error, "#{error.class}: #{error.message}"]
        end

        writer.write(Marshal.dump(payload))
        writer.close
        exit!(payload.first == :ok ? 0 : 1)
      end

      writer.close
      [pid, reader]
    end

    def collect(pid, reader)
      reader.binmode
      payload = reader.read
      reader.close
      _, status = Process.wait2(pid)
      outcome, value = result(payload)
      raise Error, "worker #{pid} failed (#{status}): #{value}" unless status.success? && outcome == :ok

      value
    end

    def result(payload)
      payload.empty? ? [:error, "no result"] : Marshal.load(payload)
    rescue ArgumentError, TypeError
      [:error, "truncated result"]
    end
  end
end
