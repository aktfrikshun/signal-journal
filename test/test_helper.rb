ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

db_config = ActiveRecord::Base.connection_db_config
database_name = db_config&.database.to_s

if database_name.blank?
  abort "Refusing to run tests without a configured test database."
end

if database_name.match?(/development|production/i)
  abort "Refusing to run tests against non-test database #{database_name.inspect}."
end

unless database_name.match?(/test/i)
  abort "Refusing to run tests against database #{database_name.inspect} because it does not look like a test database."
end

class ActiveSupport::TestCase
  # Keep tests isolated until worker DB naming is explicitly proven safe.
  parallelize(workers: ENV.fetch("PARALLEL_WORKERS", "1").to_i)

  # Add more helper methods to be used by all tests here...
end
