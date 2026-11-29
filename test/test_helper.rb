require 'simplecov'

SimpleCov.start 'rails' do
  enable_coverage :branch

  group 'Operations', 'operations'
  group 'Queries', 'queries'
  group 'Services', 'services'
end

ENV['RAILS_ENV'] ||= 'test'

# Required at boot, the actual API is stubbed with WebMock in the tests
ENV['PAYREXX_API_KEY'] ||= 'test-payrexx-api-key'
require_relative '../config/environment'
require 'rails/test_help'
require 'webmock/minitest'
require 'pry-byebug'
require_relative 'test_data_factory'

# Tests must never talk to external services. Localhost stays allowed for the
# system tests, which drive a browser through a local webdriver.
WebMock.disable_net_connect!(allow_localhost: true)

class ApplicationTest < ActiveSupport::TestCase
  include ::TestDataFactory

  setup do
    ::Operations::Admin::FeatureFlag::Reinitialize.run
    ::FeatureFlag.find_each do |flag|
      flag.update(enabled: true)
    end
  end

  teardown do
    restore_figaro_env
  end

  # Overrides a Figaro setting for the current test. Figaro looks keys up in
  # ENV case-insensitively and config/application.yml may add lowercase
  # duplicates, so all variants are replaced. Pass nil to unset the setting.
  def override_figaro_env(key, value)
    @figaro_env_backup ||= {}
    ::ENV.select { |k, _| k.casecmp?(key) }.each do |k, v|
      @figaro_env_backup[k] = v unless @figaro_env_backup.key?(k)
      ::ENV.delete(k)
    end
    @figaro_env_backup[key.upcase] = nil unless @figaro_env_backup.key?(key.upcase)
    ::ENV[key.upcase] = value
  end

  def restore_figaro_env
    @figaro_env_backup&.each { |k, v| ::ENV[k] = v }
    @figaro_env_backup = nil
  end

  def store(key, value)
    test_data[key] = value
  end

  def fetch(key)
    fail "Key #{key} not found" unless test_data.key?(key)

    test_data[key]
  end

  # Usage of the below methods:
  #
  # as_user ::User.first do
  #   op = build_op ::Operations::Event::Index
  #   assert op.respond_to?(:events)
  # end
  #
  # The cases for the run_op and run_op! are similar
  def as_user(user)
    @context = RailsOps::Context.new(user: user, ability: Ability.new(user))
    yield
  ensure
    @context = nil
  end

  def run_op(operation, *)
    fail 'Can only be used within the `as_user` block' if @context.nil?

    @context.run(operation, *)
  end

  def run_op!(operation, *)
    fail 'Can only be used within the `as_user` block' if @context.nil?

    @context.run!(operation, *)
  end

  def build_op(operation, *)
    fail 'Can only be used within the `as_user` block' if @context.nil?

    operation.new(@context, *)
  end

  private

  def test_data
    @test_data ||= {}
  end
end
