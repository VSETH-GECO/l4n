module TimetableHelper
  # Options that turn a timetable entry into a link. Links to other sites open
  # in a new tab, links within this site open in the same tab.
  def timetable_entry_link_options(entry)
    return {} if entry.link.blank?

    return { href: entry.link } unless external_link?(entry.link)

    { href: entry.link, target: '_blank', rel: 'noopener' }
  end

  def external_link?(url)
    host = URI.parse(url).host
    host.present? && host != request.host
  rescue URI::InvalidURIError
    false
  end
end
