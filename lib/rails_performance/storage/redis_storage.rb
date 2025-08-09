# frozen_string_literal: true

module RailsPerformance
  module Storage
    class RedisStorage
      def initialize(url: nil, client: nil)
        @redis = client || Redis.new(url: url)
      end

      def keys(pattern)
        @redis.keys(pattern)
      end

      def mget(keys)
        @redis.mget(Array(keys))
      end

      def set(key, value, ex: nil)
        if ex
          @redis.set(key, value, ex: ex)
        else
          @redis.set(key, value)
        end
      end

      def get(key)
        @redis.get(key)
      end

      def flushdb
        @redis.flushdb
      end
    end
  end
end
