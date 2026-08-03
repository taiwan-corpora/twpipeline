# frozen_string_literal: true

require "fiddle"

module TWPipeline
  module Rusage
    SELF = 0
    CHILDREN = -1
    MAXRSS_OFFSET = Fiddle::SIZEOF_LONG * 4
    SCALE = RUBY_PLATFORM.include?("darwin") ? 1 : 1024

    class << self
      def available? = !getrusage.nil?

      def max_rss(who)
        return 0 unless available?

        buffer = Fiddle::Pointer.malloc(Fiddle::SIZEOF_LONG * 32, Fiddle::RUBY_FREE)
        return 0 unless getrusage.call(who, buffer).zero?

        buffer[MAXRSS_OFFSET, Fiddle::SIZEOF_LONG].unpack1("l!") * SCALE
      end

      def peak = max_rss(SELF) + max_rss(CHILDREN)

      private

      def getrusage
        return @getrusage if defined?(@getrusage)

        @getrusage = Fiddle::Function.new(
          Fiddle.dlopen(nil)["getrusage"],
          [Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP],
          Fiddle::TYPE_INT
        )
      rescue Fiddle::DLError, NameError
        @getrusage = nil
      end
    end
  end
end
