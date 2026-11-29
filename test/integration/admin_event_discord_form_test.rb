require 'test_helper'

# The event form offers the servers of the Discord bot and a Discord specific
# description, if a bot token is configured.
class AdminEventDiscordFormTest < ActionDispatch::IntegrationTest
  include ::TestDataFactory
  include Devise::Test::IntegrationHelpers

  API = 'https://discord.com/api/v10'.freeze

  setup do
    ::Operations::Admin::FeatureFlag::Reinitialize.run
    ::FeatureFlag.find_each { |flag| flag.update(enabled: true) }
    Rails.cache.delete(::Services::Discord::Client::GUILDS_CACHE_KEY)

    @previous_env = ENV.select { |key, _| key.casecmp?('DISCORD_BOT_AUTH') }
    @previous_env.each_key { |key| ENV.delete(key) }
    ENV['DISCORD_BOT_AUTH'] = 'test-token'

    admin = create_user
    admin.confirm
    admin.user_permissions.create!(permission: 'event_admin', mode: 'manage')
    sign_in admin
  end

  teardown do
    ENV.delete('DISCORD_BOT_AUTH')
    ENV.update(@previous_env)
    Rails.cache.delete(::Services::Discord::Client::GUILDS_CACHE_KEY)
  end

  def test_form_lists_the_bot_servers
    stub_request(:get, "#{API}/users/@me/guilds").to_return(
      status:  200,
      body:    [
        { id: '1', name: '$Main', permissions: (1 << 33).to_s },
        { id: '2', name: '$Other', permissions: '0' },
        { id: '3', name: 'Real server', permissions: (1 << 33).to_s }
      ].to_json,
      headers: { 'Content-Type' => 'application/json' }
    )

    get '/admin/events/new'

    assert_response :success
    assert_select 'select[name="event[discord_guild_id]"] option[value="1"]:not([disabled])', '$Main'
    assert_select 'select[name="event[discord_guild_id]"] option[value="2"][disabled]'
    # Outside of production, only test servers are offered
    assert_select 'select[name="event[discord_guild_id]"] option[value="3"]', count: 0
    assert_select 'textarea[name="event[discord_description]"][data-toolbar="discord"][data-max-length]'
  end

  def test_form_works_when_discord_is_down
    stub_request(:get, "#{API}/users/@me/guilds").to_return(status: 500)

    get '/admin/events/new'

    assert_response :success
    assert_select '.alert-warning', /Could not load the Discord servers/
  end
end
