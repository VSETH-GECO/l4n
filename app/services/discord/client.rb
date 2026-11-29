require 'httparty'

module Services
  module Discord
    # Minimal client for the parts of the Discord REST API we use, authenticated
    # with the bot token in DISCORD_BOT_AUTH.
    #
    # Rate limits (https://discord.com/developers/docs/topics/rate-limits) are
    # handled per client instance, so use one instance for a batch of requests:
    # - The X-RateLimit-* headers are tracked per route, and the client waits for
    #   the reset before sending a request to a route with no requests left.
    # - On a 429 it waits for retry_after and retries.
    # - If Discord asks to wait longer than MAX_WAIT, it raises RateLimited
    #   instead of blocking, the caller should stop and try again later.
    class Client
      BASE_URL = 'https://discord.com/api/v10'.freeze
      USER_AGENT = 'DiscordBot (https://github.com/VSETH-GECO/l4n, 1.0)'.freeze
      TIMEOUT = 10
      MAX_ATTEMPTS = 5
      MAX_WAIT = 60

      # Permission bits, see https://discord.com/developers/docs/topics/permissions
      ADMINISTRATOR = 1 << 3
      MANAGE_EVENTS = 1 << 33
      CREATE_EVENTS = 1 << 44
      EVENT_PERMISSIONS = ADMINISTRATOR | MANAGE_EVENTS | CREATE_EVENTS

      GUILDS_CACHE_KEY = 'discord/guilds'.freeze
      TEST_GUILD_PREFIX = '$'.freeze

      class Error < StandardError
        attr_reader :status

        def initialize(message, status: nil)
          super(message)
          @status = status
        end
      end

      class NotFound < Error; end

      # The token is invalid. Repeated 401s count towards Discord's limit of
      # invalid requests, so callers should stop sending further requests.
      class Unauthorized < Error; end

      class RateLimited < Error; end

      Guild = Struct.new(:id, :name, :can_manage_events, keyword_init: true)

      def self.configured?
        Figaro.env.discord_bot_auth.present?
      end

      # Test guilds are the ones whose name starts with TEST_GUILD_PREFIX.
      # Production only uses the other guilds, all other environments only test
      # guilds. Development may use the production bot token (and a copy of the
      # production database), and must never change the real servers.
      def self.usable_guild?(guild)
        test_guild = guild.name.start_with?(TEST_GUILD_PREFIX)
        Rails.env.production? ? !test_guild : test_guild
      end

      # The usable guilds the bot is a member of, cached for a few minutes since
      # this is called when rendering the event form. Nil if the API fails.
      def self.cached_guilds
        guilds = Rails.cache.fetch(GUILDS_CACHE_KEY, expires_in: 5.minutes) { new.guilds }
        guilds.select { |guild| usable_guild?(guild) }
      rescue Error => e
        Rails.logger.warn("Could not fetch Discord guilds: #{e.message}")
        nil
      end

      def guilds
        request(:get, '/users/@me/guilds').map do |guild|
          Guild.new(
            id:                guild['id'],
            name:              guild['name'],
            can_manage_events: guild['permissions'].to_i.anybits?(EVENT_PERMISSIONS)
          )
        end
      end

      def create_scheduled_event(guild_id, payload)
        request(:post, "/guilds/#{guild_id}/scheduled-events", payload)
      end

      def update_scheduled_event(guild_id, event_id, payload)
        request(:patch, "/guilds/#{guild_id}/scheduled-events/#{event_id}", payload)
      end

      # Deleting an event that no longer exists on Discord counts as success
      def delete_scheduled_event(guild_id, event_id)
        request(:delete, "/guilds/#{guild_id}/scheduled-events/#{event_id}")
      rescue NotFound
        nil
      end

      private

      def request(method, path, payload = nil)
        route = route_key(method, path)

        MAX_ATTEMPTS.times do |attempt|
          wait_for_bucket(route)
          response = perform_request(method, path, payload)
          track_bucket(route, response)

          if response.code == 429
            retry_after = retry_after(response)
            fail_rate_limited(retry_after) if retry_after > MAX_WAIT || attempt == MAX_ATTEMPTS - 1

            sleep(retry_after)
            next
          end

          return handle_response(response)
        end
      end

      def perform_request(method, path, payload)
        options = { headers: headers, timeout: TIMEOUT }
        options[:body] = payload.to_json unless payload.nil?
        HTTParty.public_send(method, "#{BASE_URL}#{path}", options)
      rescue HTTParty::Error, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError => e
        fail Error, "Discord API request failed: #{e.message}"
      end

      def handle_response(response)
        case response.code
        when 200..299
          response.parsed_response
        when 401
          fail Unauthorized.new(error_message(response), status: 401)
        when 404
          fail NotFound.new(error_message(response), status: 404)
        else
          fail Error.new(error_message(response), status: response.code)
        end
      end

      def error_message(response)
        body = response.parsed_response
        detail = body.is_a?(Hash) ? body['message'] : nil
        detail ||= response.body.to_s.truncate(200)
        details = body.is_a?(Hash) && body['errors'] ? " #{body['errors'].to_json.truncate(500)}" : ''
        "Discord API error #{response.code}: #{detail}#{details}"
      end

      # Discord's rate limit buckets are per route and per guild, but not per
      # scheduled event, so the event IDs are left out of the key
      def route_key(method, path)
        "#{method.upcase} #{path.sub(%r{(/scheduled-events)/\d+}, '\\1/:id')}"
      end

      def buckets
        @buckets ||= {}
      end

      def wait_for_bucket(route)
        bucket = buckets[route]
        return if bucket.nil? || bucket[:remaining].positive?

        wait = bucket[:reset_at] - monotonic_now
        return unless wait.positive?

        fail_rate_limited(wait) if wait > MAX_WAIT
        sleep(wait)
      end

      def track_bucket(route, response)
        remaining = response.headers['x-ratelimit-remaining']
        reset_after = response.headers['x-ratelimit-reset-after']
        return if remaining.nil? || reset_after.nil?

        buckets[route] = { remaining: remaining.to_i, reset_at: monotonic_now + reset_after.to_f }
      end

      def retry_after(response)
        body = response.parsed_response
        seconds = body.is_a?(Hash) && body['retry_after'] ? body['retry_after'].to_f : response.headers['retry-after'].to_f
        # Never retry instantly, that would only produce another 429
        [seconds, 0.5].max
      end

      def fail_rate_limited(seconds)
        fail RateLimited.new("Discord API rate limit hit, retry in #{seconds.ceil} seconds", status: 429)
      end

      def monotonic_now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def headers
        {
          'Authorization' => authorization,
          'User-Agent'    => USER_AGENT,
          'Content-Type'  => 'application/json'
        }
      end

      # The existing gameaccount code passes DISCORD_BOT_AUTH as the whole
      # header value, so accept the token with or without the "Bot " prefix.
      def authorization
        token = Figaro.env.discord_bot_auth!
        token.start_with?('Bot ') ? token : "Bot #{token}"
      end
    end
  end
end
