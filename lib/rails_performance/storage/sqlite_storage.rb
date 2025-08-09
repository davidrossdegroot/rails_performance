# frozen_string_literal: true

require "active_record"
require "fileutils"

module RailsPerformance
  module Storage
    # Minimal SQLite storage using a single table of key/value/expire_at
    class SqliteStorage
      TABLE_NAME = "rails_performance_kv"

      def initialize
        ensure_connection!
        ensure_table!
      end

      def keys(pattern)
        like = pattern_to_like(pattern)
        rows = connection.exec_query("SELECT k FROM #{TABLE_NAME} WHERE k LIKE ? AND (expire_at IS NULL OR expire_at > ?)",
          "SQL", [[nil, like], [nil, Time.now.to_i]])
        rows.map { |r| r["k"] }
      end

      def mget(keys)
        return [] if Array(keys).empty?
        rows = connection.exec_query("SELECT k, v FROM #{TABLE_NAME} WHERE k IN (#{Array.new(keys.size, "?").join(",")}) AND (expire_at IS NULL OR expire_at > ?)",
          "SQL", Array(keys).map { |k| [nil, k] } + [[nil, Time.now.to_i]])
        hash = rows.to_a.to_h { |r| [r["k"], r["v"]] }
        Array(keys).map { |k| hash[k] }
      end

      def set(key, value, ex: nil)
        expire_at = ex ? (Time.now.to_i + ex.to_i) : nil
        connection.exec_insert(
          "INSERT INTO #{TABLE_NAME} (k, v, expire_at) VALUES (?, ?, ?)\n           ON CONFLICT(k) DO UPDATE SET v=excluded.v, expire_at=excluded.expire_at",
          "SQL", [[nil, key], [nil, value], [nil, expire_at]]
        )
      end

      def get(key)
        row = connection.exec_query("SELECT v, expire_at FROM #{TABLE_NAME} WHERE k = ?", "SQL", [[nil, key]]).first
        return nil unless row
        return nil if row["expire_at"] && row["expire_at"].to_i <= Time.now.to_i
        row["v"]
      end

      def flushdb
        connection.exec_delete("DELETE FROM #{TABLE_NAME}")
      end

      private

      def connection
        ActiveRecord::Base.connection
      end

      def ensure_connection!
        # use existing Rails connection (sqlite for dummy app)
        raise "ActiveRecord connection not established" unless ActiveRecord::Base.connected?
      end

      def ensure_table!
        return if connection.table_exists?(TABLE_NAME)
        connection.create_table(TABLE_NAME, if_not_exists: true, id: false) do |t|
          t.string :k, primary_key: true
          t.text :v
          t.integer :expire_at
        end
        connection.add_index(TABLE_NAME, :k, unique: true) unless connection.index_exists?(TABLE_NAME, :k)
      end

      def pattern_to_like(pattern)
        pattern.to_s.gsub("*", "%")
      end
    end
  end
end
