module Operations::Discord
  # Syncs events to Discord as guild scheduled events, one per event date. The
  # website is the source of truth: changes made on Discord get overwritten.
  #
  # An event date is synced to the event's Discord guild while the event is
  # published. Events on Discord are deleted when the event is unpublished, its
  # guild changes or the date (or the whole event) is deleted. Dates that
  # already started are neither created nor updated anymore, as Discord only
  # accepts start times in the future.
  #
  # Pass an event_id to sync only that event; without it, all events are
  # synced. Deleted dates are always cleaned up. Errors are stored in
  # Event#discord_sync_error and retried on the next run.
  #
  # Outside of production, only test guilds are touched, see
  # Services::Discord::Client.usable_guild?.
  class SyncEvents < RailsOps::Operation
    # Arbitrary key for the Postgres advisory lock that prevents two syncs
    # (e.g. a job and the cron run) from creating the same event twice
    LOCK_KEY = 4_200_316_401

    # Errors after which further requests are pointless (and would count towards
    # Discord's invalid request limit), so the whole run is stopped
    ABORTING_ERRORS = [Services::Discord::Client::RateLimited, Services::Discord::Client::Unauthorized].freeze

    schema3 do
      int? :event_id, cast_str: true
    end

    def perform
      return unless Services::Discord::Client.configured?

      with_lock do
        delete_orphans
        events.each { |event| sync_event(event) }
      end
    rescue *ABORTING_ERRORS => e
      # Everything that was not synced yet is retried by the next run
      Rails.logger.warn("Discord sync aborted: #{e.message}")
    end

    private

    def client
      @client ||= Services::Discord::Client.new
    end

    def with_lock
      connection = ActiveRecord::Base.connection
      connection.execute("SELECT pg_advisory_lock(#{LOCK_KEY})")
      yield
    ensure
      connection.execute("SELECT pg_advisory_unlock(#{LOCK_KEY})")
    end

    def events
      scope = if osparams.event_id
                ::Event.where(id: osparams.event_id)
              else
                ::Event.where.not(discord_guild_id: nil)
                       .or(::Event.where(id: ::EventDate.joins(:discord_scheduled_event).select(:event_id)))
              end

      scope.includes(event_dates: :discord_scheduled_event)
    end

    def delete_orphans
      ::DiscordScheduledEvent.orphaned.find_each do |record|
        next unless usable_guild?(record.guild_id)

        client.delete_scheduled_event(record.guild_id, record.discord_id)
        record.destroy!
      rescue *ABORTING_ERRORS
        fail
      rescue Services::Discord::Client::Error => e
        Rails.logger.warn("Could not delete Discord scheduled event #{record.discord_id}: #{e.message}")
      end
    end

    def sync_event(event)
      event.event_dates.each { |event_date| sync_event_date(event, event_date) }
      store_sync_error(event, unusable_guild_message(event))
    rescue Services::Discord::Client::Error => e
      store_sync_error(event, e.message)
      fail if ABORTING_ERRORS.any? { |error_class| e.is_a?(error_class) }
    end

    # Skips validations and updated_at on purpose, this is not an edit of the event
    def store_sync_error(event, message)
      return if event.discord_sync_error == message

      event.update_column(:discord_sync_error, message) # rubocop:disable Rails/SkipsModelValidations
    end

    # Not checked in production, where it would only cost an extra request per
    # run: the event form doesn't offer test guilds there anyway.
    def usable_guild?(guild_id)
      return true if Rails.env.production?

      @usable_guild_ids ||= client.guilds.select { |guild| Services::Discord::Client.usable_guild?(guild) }.map(&:id)
      @usable_guild_ids.include?(guild_id)
    end

    def unusable_guild_message(event)
      return if event.discord_guild_id.blank? || usable_guild?(event.discord_guild_id)

      _('Discord|Not synced: outside of production, only servers whose name starts with "%{prefix}" are used') %
        { prefix: Services::Discord::Client::TEST_GUILD_PREFIX }
    end

    def sync_event_date(event, event_date)
      record = event_date.discord_scheduled_event
      # Events on guilds that must not be touched are left alone entirely
      return if record && !usable_guild?(record.guild_id)

      guild_id = event.published? ? event.discord_guild_id.presence : nil
      guild_id = nil if guild_id && !usable_guild?(guild_id)

      # Remove the event from Discord if it should not be there (anymore)
      if record && record.guild_id != guild_id
        client.delete_scheduled_event(record.guild_id, record.discord_id)
        record.destroy!
        record = nil
      end

      return if guild_id.nil? || !event_date.start_date.future?

      payload = Services::Discord::ScheduledEventPayload.build(event, event_date)
      digest = payload_digest(event, payload)

      if record
        update_scheduled_event(event, event_date, record, payload, digest)
      else
        create_scheduled_event(event, event_date, guild_id, payload, digest)
      end
    end

    # The banner is represented by its fingerprint instead of the image data,
    # which is only loaded when a request is actually sent. Without a banner,
    # the digest is the same as before banners existed.
    def payload_digest(event, payload)
      fingerprint = Services::Discord::ScheduledEventPayload.image_fingerprint(event)
      payload = payload.merge(image: fingerprint) if fingerprint
      Digest::SHA256.hexdigest(payload.to_json)
    end

    # Loaded once per event, all of its dates use the same image
    def image_data(event)
      @image_data ||= {}
      return @image_data[event.id] if @image_data.key?(event.id)

      @image_data[event.id] = Services::Discord::ScheduledEventPayload.image_data(event)
    end

    # The image is always sent, a nil image removes a cover that was set on
    # Discord or belonged to a banner that was removed since
    def update_scheduled_event(event, event_date, record, payload, digest)
      return if record.payload_digest == digest

      client.update_scheduled_event(record.guild_id, record.discord_id, payload.merge(image: image_data(event)))
      record.update!(payload_digest: digest)
    rescue Services::Discord::Client::NotFound
      # Deleted on Discord in the meantime, create it again
      record.destroy!
      create_scheduled_event(event, event_date, record.guild_id, payload, digest)
    end

    def create_scheduled_event(event, event_date, guild_id, payload, digest)
      image = image_data(event)
      payload = payload.merge(image: image) if image
      response = client.create_scheduled_event(guild_id, payload)
      ::DiscordScheduledEvent.create!(event_date: event_date, guild_id: guild_id, discord_id: response['id'], payload_digest: digest)
    end
  end
end
