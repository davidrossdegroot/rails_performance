require "browser"
require "active_support/core_ext/integer"
require_relative "rails_performance/version"
require_relative "rails_performance/rails/query_builder"
require_relative "rails_performance/rails/middleware"
require_relative "rails_performance/models/base_record"
require_relative "rails_performance/models/request_record"
require_relative "rails_performance/models/sidekiq_record"
require_relative "rails_performance/models/delayed_job_record"
require_relative "rails_performance/models/grape_record"
require_relative "rails_performance/models/trace_record"
require_relative "rails_performance/models/rake_record"
require_relative "rails_performance/models/resource_record"
require_relative "rails_performance/models/custom_record"
require_relative "rails_performance/data_source"
require_relative "rails_performance/utils"
require_relative "rails_performance/reports/base_report"
require_relative "rails_performance/reports/requests_report"
require_relative "rails_performance/reports/crash_report"
require_relative "rails_performance/reports/response_time_report"
require_relative "rails_performance/reports/throughput_report"
require_relative "rails_performance/reports/recent_requests_report"
require_relative "rails_performance/reports/slow_requests_report"
require_relative "rails_performance/reports/breakdown_report"
require_relative "rails_performance/reports/trace_report"
require_relative "rails_performance/reports/percentile_report"
require_relative "rails_performance/reports/resources_report"
require_relative "rails_performance/extensions/trace"
require_relative "rails_performance/thread/current_request"

# Storage backends (Redis or SQLite via ActiveRecord)
require_relative "rails_performance/storage/redis_storage"
require_relative "rails_performance/storage/sqlite_storage"

module RailsPerformance
  FORMAT = "%Y%m%dT%H%M"

  # Select storage backend: 'redis' (default) or 'solid' (sqlite/ActiveRecord)
  mattr_accessor :storage_backend
  @@storage_backend = ENV["RAILS_PERFORMANCE_STORAGE_BACKEND"].presence || "redis"

  # Internal storage instance
  mattr_accessor :storage
  @@storage = nil

  # Backward-compatible accessor for legacy code/tests that call Redis methods like flushdb
  class RedisCompatibility
    def initialize(storage)
      @storage = storage
    end

    def keys(pattern)
      @storage.keys(pattern)
    end

    def mget(keys)
      @storage.mget(Array(keys))
    end

    def set(key, value, ex: nil)
      @storage.set(key, value, ex: ex)
    end

    def get(key)
      @storage.get(key)
    end

    def flushdb
      @storage.flushdb
    end
  end

  # Keep the old API but make it a thin wrapper around the chosen storage
  mattr_accessor :redis
  @@redis = nil

  mattr_accessor :duration
  @@duration = 4.hours

  mattr_accessor :recent_requests_time_window
  @@recent_requests_time_window = 60.minutes

  mattr_accessor :recent_requests_limit
  @@recent_requests_limit = nil

  mattr_accessor :slow_requests_time_window
  @@slow_requests_time_window = 4.hours

  mattr_accessor :slow_requests_limit
  @@recent_requests_limit = 500

  mattr_accessor :slow_requests_threshold
  @@slow_requests_threshold = 500

  mattr_accessor :debug
  @@debug = false

  mattr_accessor :enabled
  @@enabled = true

  # default path where to mount gem
  mattr_accessor :mount_at
  @@mount_at = "/rails/performance"

  # Enable http basic authentication
  mattr_accessor :http_basic_authentication_enabled
  @@http_basic_authentication_enabled = false

  # Enable http basic authentication
  mattr_accessor :http_basic_authentication_user_name
  @@http_basic_authentication_user_name = "rails_performance"

  # Enable http basic authentication
  mattr_accessor :http_basic_authentication_password
  @@http_basic_authentication_password = "password12"

  # If you want to enable access by specific conditions
  mattr_accessor :verify_access_proc
  @@verify_access_proc = proc { |_| true }

  mattr_reader :ignored_endpoints
  def self.ignored_endpoints=(endpoints)
    @@ignored_endpoints = Set.new(endpoints)
  end
  @@ignored_endpoints = []

  mattr_reader :ignored_paths
  def self.ignored_paths=(paths)
    @@ignored_paths = Set.new(paths)
  end
  @@ignored_paths = []

  # skip requests if it's inside Rails Performance view
  mattr_accessor :skip
  @@skip = false

  # config home button link
  mattr_accessor :home_link
  @@home_link = "/"

  # skip performance tracking for these rake tasks
  mattr_accessor :skipable_rake_tasks
  @@skipable_rake_tasks = []

  # add custom payload to the request
  mattr_accessor :custom_data_proc
  @@custom_data_proc = nil

  # include rake tasks
  mattr_accessor :include_rake_tasks
  @@include_rake_tasks = false

  # include custom events
  mattr_accessor :include_custom_events
  @@include_custom_events = true

  # Trace details view configuration
  mattr_accessor :ignore_trace_headers
  @@ignore_trace_headers = ["datetimei"]

  # System monitor duration (expiration time)
  mattr_accessor :system_monitor_duration
  @@system_monitor_duration = 24.hours

  mattr_accessor :url_options
  @@url_options = nil

  # -- internal usage --
  # to store the resource monitor instance
  mattr_accessor :_resource_monitor
  @@_resource_monitor = nil

  # to check if we are running in console mode
  mattr_accessor :_running_mode
  @@_running_mode = nil

  # by default we don't want to monitor resources, but we can enable it by adding required gems
  mattr_accessor :_resource_monitor_enabled
  @@_resource_monitor_enabled = false

  def self.setup
    yield(self)
    setup_storage!
  end

  def self.setup_storage!
    # If legacy config.redis is set to a Redis client, use it
    if defined?(::Redis) && defined?(@@redis) && @@redis.is_a?(::Redis)
      @@storage = RailsPerformance::Storage::RedisStorage.new(client: @@redis)
      @@redis = RedisCompatibility.new(@@storage)
      return
    end

    case @@storage_backend.to_s
    when "redis"
      # Try to build Redis storage; fail with helpful message if redis gem is missing
      begin
        require "redis"
      rescue LoadError
        raise "redis gem is not available. Add `gem 'redis'` to your Gemfile or set RAILS_PERFORMANCE_STORAGE_BACKEND=solid"
      end
      url = ENV["REDIS_URL"].presence || "redis://127.0.0.1:6379/0"
      @@storage = RailsPerformance::Storage::RedisStorage.new(url: url)
    else # "solid" or anything else
      @@storage = RailsPerformance::Storage::SqliteStorage.new
    end

    @@redis = RedisCompatibility.new(@@storage)
  end

  def self.log(message)
    return unless RailsPerformance.debug

    if ::Rails.logger
      ::Rails.logger.debug(message)
    else
      puts(message)
    end
  end
end

require "rails_performance/engine"

require_relative "rails_performance/gems/custom_ext"
RailsPerformance.extend RailsPerformance::Gems::CustomExtension
