require 'test_helper'

module Unit
  module Services
    class DiscordScheduledEventPayloadTest < ApplicationTest
      setup do
        override_figaro_env('APPLICATION_DOMAIN', 'l4n.example.com')
      end

      def test_uses_the_discord_description
        event = create_event(description: 'The long website description', discord_description: 'Short **pitch**')

        assert_equal "Short **pitch**\n\n#{link(event)}", description(event)
      end

      def test_falls_back_to_the_shortened_description
        event = create_event(description: "#{'Lorem ipsum dolor sit amet. ' * 30}\n\n#{'More text. ' * 100}")

        assert_equal 1000, ::Services::Discord::ScheduledEventPayload::DESCRIPTION_MAX_LENGTH
        assert_operator description(event).length, :<=, 1000
        assert description(event).end_with?("amet.…\n\n#{link(event)}")
      end

      def test_only_the_link_without_description
        event = create_event(description: '![only an image](https://example.com/a.png)')

        assert_equal link(event), description(event)
      end

      def test_discord_description_is_limited_by_the_link_length
        event = create_event
        max_length = 1000 - "\n\n#{link(event)}".length

        assert_equal max_length, event.discord_description_max_length

        event.discord_description = 'a' * max_length

        assert_predicate event, :valid?

        event.discord_description = 'a' * (max_length + 1)

        assert_not event.valid?
        assert_includes event.errors[:discord_description], "Is too long (maximum is #{max_length} characters)"
      end

      def test_new_events_assume_one_more_id_digit
        existing = create_event
        new_event = ::Event.new(title: 'New')
        digits = existing.id.to_s.length

        assert_equal existing.discord_description_max_length - 1, new_event.discord_description_max_length
        assert_includes ::Services::Discord::ScheduledEventPayload.link_line(new_event), "/events/#{'9' * (digits + 1)}"
      end

      def test_windows_line_breaks_count_as_one_character
        event = create_event
        event.discord_description = "#{'a' * (event.discord_description_max_length - 2)}\r\nb"

        assert_predicate event, :valid?
      end

      private

      def description(event)
        ::Services::Discord::ScheduledEventPayload.description(event)
      end

      def link(event)
        "🔗 All details: https://l4n.example.com/events/#{event.id}"
      end

      def create_event(attrs = {})
        ::Event.create!({
          title:                  'LAN Night',
          event_dates_attributes: [{ start_date: 3.days.from_now, end_date: 4.days.from_now }]
        }.merge(attrs))
      end
    end
  end
end
