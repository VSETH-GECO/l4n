require 'test_helper'
require 'vips'

module Unit
  module Operations
    module Discord
      class SyncEventsTest < ApplicationTest
        include ActiveJob::TestHelper

        GUILD_ID = '111111111111111111'.freeze
        OTHER_GUILD_ID = '222222222222222222'.freeze
        REAL_GUILD_ID = '333333333333333333'.freeze
        API = 'https://discord.com/api/v10'.freeze

        setup do
          override_figaro_env('DISCORD_BOT_AUTH', 'test-token')
          override_figaro_env('APPLICATION_DOMAIN', 'l4n.example.com')
          @next_discord_id = 900_000_000_000_000_000

          # Outside of production, only test guilds (named "$...") are synced
          guilds = [
            { id: GUILD_ID, name: '$Test', permissions: '0' },
            { id: OTHER_GUILD_ID, name: '$Other test', permissions: '0' },
            { id: REAL_GUILD_ID, name: 'Real server', permissions: '0' }
          ]
          stub_request(:get, "#{API}/users/@me/guilds").to_return(json_response(guilds))
        end

        def test_creates_scheduled_events_for_future_dates
          create_request = stub_create(GUILD_ID)
          event = create_event(dates: [future_date, past_date])

          sync

          assert_requested create_request, times: 1
          assert_requested(:post, "#{API}/guilds/#{GUILD_ID}/scheduled-events", times: 1) do |request|
            body = JSON.parse(request.body)
            request.headers['Authorization'] == 'Bot test-token' &&
              body['name'] == 'LAN Night' &&
              body['entity_type'] == 3 &&
              body['entity_metadata'] == { 'location' => 'CAB' } &&
              body['description'] == "Bring your PC\n\n📋 All details: https://l4n.example.com/events/#{event.id}" &&
              !body.key?('image')
          end
          assert_equal 1, ::DiscordScheduledEvent.count
          assert_nil event.reload.discord_sync_error
        end

        def test_does_nothing_without_guild_or_when_unpublished
          create_event(guild_id: nil)
          create_event(published: false)

          sync

          assert_equal 0, ::DiscordScheduledEvent.count
        end

        def test_does_not_resend_unchanged_events
          stub_create(GUILD_ID)
          create_event
          sync

          WebMock::RequestRegistry.instance.reset!
          sync

          assert_not_requested :post, /discord\.com/
          assert_not_requested :patch, /discord\.com/
          assert_not_requested :delete, /discord\.com/
        end

        def test_updates_changed_events
          stub_create(GUILD_ID)
          event = create_event
          sync
          record = ::DiscordScheduledEvent.first

          update_request = stub_request(:patch, "#{API}/guilds/#{GUILD_ID}/scheduled-events/#{record.discord_id}")
                           .to_return(json_response({ id: record.discord_id }))
          event.update!(title: 'Renamed')
          sync

          assert_requested update_request
          assert_requested(:patch, %r{/scheduled-events/#{record.discord_id}\z}) { |request| JSON.parse(request.body)['name'] == 'Renamed' }
        end

        def test_recreates_events_deleted_on_discord
          create_request = stub_create(GUILD_ID)
          event = create_event
          sync
          record = ::DiscordScheduledEvent.first

          stub_request(:patch, "#{API}/guilds/#{GUILD_ID}/scheduled-events/#{record.discord_id}")
            .to_return(status: 404, body: { message: 'Unknown Guild Scheduled Event' }.to_json, headers: { 'Content-Type' => 'application/json' })
          event.update!(title: 'Renamed')
          sync

          assert_requested create_request, times: 2
          assert_equal 1, ::DiscordScheduledEvent.count
          assert_not_equal record.discord_id, ::DiscordScheduledEvent.first.discord_id
        end

        def test_deletes_events_when_unpublished
          stub_create(GUILD_ID)
          event = create_event
          sync
          record = ::DiscordScheduledEvent.first

          delete_request = stub_delete(GUILD_ID, record.discord_id)
          event.update!(published: false)
          sync

          assert_requested delete_request
          assert_equal 0, ::DiscordScheduledEvent.count
        end

        def test_moves_events_when_guild_changes
          stub_create(GUILD_ID)
          event = create_event
          sync
          record = ::DiscordScheduledEvent.first

          delete_request = stub_delete(GUILD_ID, record.discord_id)
          create_request = stub_create(OTHER_GUILD_ID)
          event.update!(discord_guild_id: OTHER_GUILD_ID)
          sync

          assert_requested delete_request
          assert_requested create_request
          assert_equal OTHER_GUILD_ID, ::DiscordScheduledEvent.first.guild_id
        end

        def test_deletes_events_of_deleted_dates_and_events
          stub_create(GUILD_ID)
          event = create_event(dates: [future_date, future_date(days: 10)])
          sync
          first, second = ::DiscordScheduledEvent.order(:id).to_a

          first_delete = stub_delete(GUILD_ID, first.discord_id)
          event.event_dates.order(:start_date).first.destroy!
          sync

          assert_requested first_delete
          assert_equal [second.id], ::DiscordScheduledEvent.pluck(:id)

          second_delete = stub_delete(GUILD_ID, second.discord_id)
          ::Operations::Admin::Event::Destroy.run!(id: event.id)
          sync

          assert_requested second_delete
          assert_equal 0, ::DiscordScheduledEvent.count
        end

        def test_stores_api_errors_on_the_event
          stub_request(:post, "#{API}/guilds/#{GUILD_ID}/scheduled-events")
            .to_return(status: 403, body: { message: 'Missing Permissions', code: 50_013 }.to_json, headers: { 'Content-Type' => 'application/json' })
          event = create_event

          sync

          assert_equal 'Discord API error 403: Missing Permissions', event.reload.discord_sync_error

          stub_create(GUILD_ID)
          sync

          assert_nil event.reload.discord_sync_error
        end

        def test_aborts_when_rate_limited
          rate_limited = stub_request(:post, "#{API}/guilds/#{GUILD_ID}/scheduled-events")
                         .to_return(status: 429, body: { message: 'You are being rate limited.', retry_after: 600 }.to_json,
                                    headers: { 'Content-Type' => 'application/json' })
          first = create_event
          second = create_event

          sync

          # The first request is rate limited, the remaining events are left for the next run
          assert_requested rate_limited, times: 1
          assert_match(/rate limit/, [first, second].filter_map { |event| event.reload.discord_sync_error }.join)

          stub_create(GUILD_ID)
          sync

          assert_equal 2, ::DiscordScheduledEvent.count
          assert_nil first.reload.discord_sync_error
          assert_nil second.reload.discord_sync_error
        end

        def test_does_not_touch_real_servers_outside_of_production
          event = create_event(guild_id: REAL_GUILD_ID)

          sync

          assert_not_requested :post, /discord\.com/
          assert_match(/only servers whose name starts with "\$"/, event.reload.discord_sync_error)
        end

        def test_leaves_events_on_real_servers_alone_outside_of_production
          event = create_event(guild_id: nil)
          ::DiscordScheduledEvent.create!(event_date: event.event_dates.first, guild_id: REAL_GUILD_ID, discord_id: '42')
          orphan = ::DiscordScheduledEvent.create!(event_date: nil, guild_id: REAL_GUILD_ID, discord_id: '43')

          sync

          assert_not_requested :delete, /discord\.com/
          assert_equal 2, ::DiscordScheduledEvent.count
          assert_predicate orphan.reload, :persisted?
        end

        def test_skipped_without_bot_token
          override_figaro_env('DISCORD_BOT_AUTH', nil)
          create_event

          sync

          assert_equal 0, ::DiscordScheduledEvent.count
        end

        def test_event_operations_enqueue_a_sync
          assert_enqueued_with(job: ::DiscordSyncJob) do
            create_event
          end
        end

        def test_sends_banner_as_cover_image
          stub_create(GUILD_ID)
          create_event(banner: banner_upload)

          sync

          assert_requested(:post, "#{API}/guilds/#{GUILD_ID}/scheduled-events") do |request|
            image = JSON.parse(request.body)['image']
            assert image.start_with?('data:image/jpeg;base64,')
            cover = Vips::Image.new_from_buffer(Base64.strict_decode64(image.delete_prefix('data:image/jpeg;base64,')), '')
            assert_equal [800, 320], [cover.width, cover.height]
            true
          end
        end

        def test_loads_banner_once_per_event
          stub_create(GUILD_ID)
          create_event(banner: banner_upload, dates: [future_date(days: 3), future_date(days: 10)])

          loads = count_image_loads { sync }

          assert_equal 1, loads
          assert_requested :post, "#{API}/guilds/#{GUILD_ID}/scheduled-events", times: 2
        end

        def test_does_not_resend_unchanged_banner
          stub_create(GUILD_ID)
          create_event(banner: banner_upload)
          sync

          WebMock::RequestRegistry.instance.reset!
          loads = count_image_loads { sync }

          assert_equal 0, loads
          assert_not_requested :post, /discord\.com/
          assert_not_requested :patch, /discord\.com/
        end

        def test_updates_cover_when_banner_changes_or_is_removed
          stub_create(GUILD_ID)
          event = create_event
          sync
          record = ::DiscordScheduledEvent.first
          update_url = "#{API}/guilds/#{GUILD_ID}/scheduled-events/#{record.discord_id}"
          stub_request(:patch, update_url).to_return(json_response({ id: record.discord_id }))

          update_event(event, banner: banner_upload)
          sync

          assert_requested(:patch, update_url, times: 1) { |request| JSON.parse(request.body)['image'].start_with?('data:image/jpeg;base64,') }

          WebMock::RequestRegistry.instance.reset!
          update_event(event, remove_banner: '1')
          sync

          assert_not event.reload.banner.attached?
          # An explicit null removes the cover on Discord, leaving it out would keep it
          assert_requested(:patch, update_url, times: 1) do |request|
            body = JSON.parse(request.body)
            body.key?('image') && body['image'].nil?
          end
        end

        def test_events_without_banner_keep_their_digest
          stub_create(GUILD_ID)
          event = create_event
          sync

          payload = ::Services::Discord::ScheduledEventPayload.build(event, event.event_dates.first)
          assert_equal Digest::SHA256.hexdigest(payload.to_json), ::DiscordScheduledEvent.first.payload_digest
        end

        private

        def sync
          ::Operations::Discord::SyncEvents.run!
        end

        def create_event(guild_id: GUILD_ID, published: true, dates: [future_date], banner: nil)
          attributes = {
            title:                  'LAN Night',
            published:              published,
            description:            'Bring your {{desktop}} PC',
            discord_guild_id:       guild_id,
            event_dates_attributes: dates,
            banner:                 banner
          }
          ::Operations::Admin::Event::Create.run!(event: attributes.compact).model.reload
        end

        def update_event(event, **attributes)
          ::Operations::Admin::Event::Update.run!(id: event.id, event: attributes)
        end

        # Counts how often the banner is loaded and encoded for Discord
        def count_image_loads
          payload_class = ::Services::Discord::ScheduledEventPayload
          original = payload_class.method(:image_data)
          calls = 0
          payload_class.define_singleton_method(:image_data) do |event|
            calls += 1
            original.call(event)
          end

          begin
            yield
          ensure
            payload_class.define_singleton_method(:image_data, original)
          end

          calls
        end

        def banner_upload
          Rack::Test::UploadedFile.new(file_fixture('banner.png'), 'image/png')
        end

        def future_date(days: 3)
          start_date = days.days.from_now.change(hour: 18)
          { start_date: start_date.iso8601, end_date: (start_date + 6.hours).iso8601, location: 'CAB' }
        end

        def past_date
          start_date = 30.days.ago.change(hour: 18)
          { start_date: start_date.iso8601, end_date: (start_date + 6.hours).iso8601, location: 'CAB' }
        end

        def stub_create(guild_id)
          stub_request(:post, "#{API}/guilds/#{guild_id}/scheduled-events").to_return do
            @next_discord_id += 1
            json_response({ id: @next_discord_id.to_s })
          end
        end

        def stub_delete(guild_id, discord_id)
          stub_request(:delete, "#{API}/guilds/#{guild_id}/scheduled-events/#{discord_id}").to_return(status: 204)
        end

        def json_response(body)
          { status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' } }
        end
      end
    end
  end
end
