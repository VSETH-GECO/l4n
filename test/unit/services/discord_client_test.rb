require 'test_helper'

module Unit
  module Services
    class DiscordClientTest < ApplicationTest
      API = 'https://discord.com/api/v10'.freeze

      setup do
        override_figaro_env('DISCORD_BOT_AUTH', 'Bot test-token')
      end

      def test_guilds_with_event_permissions
        manage_events = (1 << 33).to_s
        stub_request(:get, "#{API}/users/@me/guilds")
          .with(headers: { 'Authorization' => 'Bot test-token' })
          .to_return(json_response([
                                     { id: '1', name: 'Main', permissions: manage_events },
                                     { id: '2', name: 'Admin', permissions: (1 << 3).to_s },
                                     { id: '3', name: 'Readonly', permissions: '1024' }
                                   ]))

        guilds = ::Services::Discord::Client.new.guilds

        assert_equal([%w[1 Main], %w[2 Admin], %w[3 Readonly]], guilds.map { |guild| [guild.id, guild.name] })
        assert_equal [true, true, false], guilds.map(&:can_manage_events)
      end

      def test_cached_guilds_only_test_guilds_outside_of_production
        stub_request(:get, "#{API}/users/@me/guilds")
          .to_return(json_response([{ id: '1', name: 'Main', permissions: '0' }, { id: '2', name: '$Testing', permissions: '0' }]))

        assert_equal %w[$Testing], ::Services::Discord::Client.cached_guilds.map(&:name)

        begin
          previous_env = Rails.env
          Rails.env = 'production'

          assert_equal %w[Main], ::Services::Discord::Client.cached_guilds.map(&:name)
        ensure
          Rails.env = previous_env
        end
      end

      def test_retries_when_rate_limited
        client = ::Services::Discord::Client.new
        stub_request(:get, "#{API}/users/@me/guilds")
          .to_return(json_response({ message: 'You are being rate limited.', retry_after: 0.5 }, status: 429))
          .then.to_return(json_response([]))

        client.define_singleton_method(:sleep) { |_seconds| nil }

        assert_equal [], client.guilds
      end

      def test_waits_when_the_bucket_is_exhausted
        client = recording_sleeps(::Services::Discord::Client.new)
        stub_request(:post, "#{API}/guilds/1/scheduled-events")
          .to_return(json_response({ id: '10' }, headers: { 'X-RateLimit-Remaining' => '0', 'X-RateLimit-Reset-After' => '2.5' }))

        client.create_scheduled_event('1', {})

        assert_empty client.sleeps

        client.create_scheduled_event('1', {})

        assert_equal 1, client.sleeps.size
        assert_in_delta 2.5, client.sleeps.first, 0.5
      end

      def test_buckets_are_per_guild_and_route
        client = recording_sleeps(::Services::Discord::Client.new)
        exhausted = { 'X-RateLimit-Remaining' => '0', 'X-RateLimit-Reset-After' => '5' }
        stub_request(:post, "#{API}/guilds/1/scheduled-events").to_return(json_response({ id: '10' }, headers: exhausted))
        stub_request(:post, "#{API}/guilds/2/scheduled-events").to_return(json_response({ id: '11' }, headers: exhausted))
        stub_request(:patch, "#{API}/guilds/1/scheduled-events/10").to_return(json_response({ id: '10' }, headers: exhausted))
        stub_request(:patch, "#{API}/guilds/1/scheduled-events/12").to_return(json_response({ id: '12' }))

        client.create_scheduled_event('1', {})
        client.create_scheduled_event('2', {})
        client.update_scheduled_event('1', '10', {})

        assert_empty client.sleeps

        # Same bucket as the previous update, only the event ID differs
        client.update_scheduled_event('1', '12', {})

        assert_equal 1, client.sleeps.size
      end

      def test_long_retry_after_raises_instead_of_waiting
        client = recording_sleeps(::Services::Discord::Client.new)
        stub_request(:get, "#{API}/users/@me/guilds")
          .to_return(json_response({ message: 'You are being rate limited.', retry_after: 600, global: true }, status: 429))

        error = assert_raises(::Services::Discord::Client::RateLimited) { client.guilds }

        assert_match(/retry in 600 seconds/, error.message)
        assert_empty client.sleeps
      end

      def test_gives_up_after_repeated_rate_limits
        client = recording_sleeps(::Services::Discord::Client.new)
        stub_request(:get, "#{API}/users/@me/guilds")
          .to_return(json_response({ message: 'You are being rate limited.', retry_after: 1 }, status: 429))

        assert_raises(::Services::Discord::Client::RateLimited) { client.guilds }
        assert_equal ::Services::Discord::Client::MAX_ATTEMPTS - 1, client.sleeps.size
      end

      def test_delete_ignores_missing_events
        stub_request(:delete, "#{API}/guilds/1/scheduled-events/2").to_return(json_response({ message: 'Unknown' }, status: 404))

        assert_nil ::Services::Discord::Client.new.delete_scheduled_event('1', '2')
      end

      private

      def json_response(body, status: 200, headers: {})
        { status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' }.merge(headers) }
      end

      # Replaces sleep on the client, so the tests don't wait and can check the waits
      def recording_sleeps(client)
        sleeps = []
        client.define_singleton_method(:sleep) { |seconds| sleeps << seconds }
        client.define_singleton_method(:sleeps) { sleeps }
        client
      end
    end
  end
end
