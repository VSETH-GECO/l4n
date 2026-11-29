module EventsHelper
  # Weekday and date of an event date, e.g. "Saturday, 21 November" or, for
  # dates spanning several days, "Fri 30 Oct – Sun 01 Nov"
  def event_date_days(event_date)
    start_date = event_date.start_date
    end_date = event_date.end_date

    if start_date.to_date == end_date.to_date
      l(start_date, format: '%A, %d %B')
    else
      "#{l(start_date, format: '%a %d %b')} – #{l(end_date, format: '%a %d %b')}"
    end
  end

  # Times of an event date, e.g. "12:00 – 22:00"
  def event_date_times(event_date)
    "#{l(event_date.start_date, format: '%H:%M')} – #{l(event_date.end_date, format: '%H:%M')}"
  end

  # A short relative label for dates that are happening now or soon, otherwise nil
  def event_date_badge(event_date)
    now = Time.zone.now

    if now.between?(event_date.start_date, event_date.end_date)
      _('Event|Happening now')
    elsif event_date.start_date.to_date == now.to_date
      _('Event|Today')
    elsif event_date.start_date.to_date == now.to_date.tomorrow
      _('Event|Tomorrow')
    end
  end

  # A short plain text teaser of the event description. The markdown is
  # rendered first, so that the truncation can't break its syntax.
  def event_excerpt(event, length: 250)
    # Entities like &amp; are decoded, as truncate escapes the text again
    text = CGI.unescapeHTML(strip_tags(Services::Markdown.render(event.description))).squish
    truncate(text, length: length, separator: ' ')
  end

  # Options for the Discord server select of the event form: all servers the bot
  # is a member of. Servers where the bot lacks the permission to manage events
  # are disabled. The currently selected server is always kept, even if the bot
  # left it or the Discord API is unavailable.
  def discord_guild_select_options(event, guilds)
    options = (guilds || []).sort_by { |guild| guild.name.downcase }.map do |guild|
      label = guild.can_manage_events ? guild.name : _('Event|%{name} (bot lacks the "Manage Events" permission)') % { name: guild.name }
      [label, guild.id, { disabled: !guild.can_manage_events && guild.id != event.discord_guild_id }]
    end

    options.unshift([_('Event|Unknown Discord server (%{id})') % { id: event.discord_guild_id }, event.discord_guild_id]) if event.discord_guild_id.present? && options.none? { |option| option[1] == event.discord_guild_id }

    options
  end
end
