module Services
  module Discord
    # Builds the request body for a Discord guild scheduled event from an event date.
    # See https://discord.com/developers/docs/resources/guild-scheduled-event
    class ScheduledEventPayload
      PRIVACY_LEVEL_GUILD_ONLY = 2
      ENTITY_TYPE_EXTERNAL = 3

      NAME_MAX_LENGTH = 100
      DESCRIPTION_MAX_LENGTH = 1000
      LOCATION_MAX_LENGTH = 100

      def self.build(event, event_date)
        {
          name:                 event.title.truncate(NAME_MAX_LENGTH),
          description:          description(event),
          scheduled_start_time: event_date.start_date.utc.iso8601,
          scheduled_end_time:   event_date.end_date.utc.iso8601,
          privacy_level:        PRIVACY_LEVEL_GUILD_ONLY,
          entity_type:          ENTITY_TYPE_EXTERNAL,
          entity_metadata:      { location: (event_date.location.presence || AppConfig.application_name).truncate(LOCATION_MAX_LENGTH) }
        }
      end

      # Identifies the banner for change detection, so the image itself doesn't
      # have to be loaded to find out whether a scheduled event needs an update.
      # Nil without a banner.
      def self.image_fingerprint(event)
        return unless event.banner.attached?

        event.banner.blob.checksum
      end

      # The banner as a data URI, for the image field of the scheduled event.
      # Nil without a banner, which removes the cover image on Discord.
      def self.image_data(event)
        return unless event.banner.attached?

        variant = event.banner.variant(:discord).processed
        "data:#{variant.content_type};base64,#{Base64.strict_encode64(variant.download)}"
      end

      # The Discord description of the event, or else its description, made
      # Discord compatible and shortened to fit, followed by a link to the event page.
      def self.description(event)
        link = link_line(event)
        text = Services::Discord::Markdown.shorten(event.discord_description.presence || event.description, max_text_length(event))

        text.present? ? "#{text}\n\n#{link}" : link
      end

      # How long the text before the link line may be
      def self.max_text_length(event)
        DESCRIPTION_MAX_LENGTH - "\n\n#{link_line(event)}".length
      end

      def self.link_line(event)
        "🔗 #{_('Discord|All details: %{url}') % { url: event_url(event) }}"
      end

      # New events have no ID yet. Only the length of the ID matters here (for the
      # length limit), so one more digit than the highest existing ID is assumed.
      # This is on the safe side when the next ID has more digits, e.g. because
      # the latest events were deleted and their IDs are not reused.
      def self.event_url(event)
        id = event.id || ('9' * (::Event.maximum(:id).to_i.to_s.length + 1))
        Rails.application.routes.url_helpers.event_url(id, host: Figaro.env.application_domain.presence || 'localhost', protocol: 'https')
      end
    end
  end
end
