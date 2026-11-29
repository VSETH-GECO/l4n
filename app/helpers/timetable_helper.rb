module TimetableHelper
  # Sizes of timetable entries in rem, which have to match timetable.sass
  TIMETABLE_ENTRY_GAP_REM = 0.125
  TIMETABLE_ENTRY_PADDING_REM = 0.375
  TIMETABLE_ENTRY_TITLE_LINE_HEIGHT_REM = 1.25
  TIMETABLE_ENTRY_TIME_LINE_HEIGHT_REM = 1.125

  # How many lines of the title fit into the entry next to the time, such that
  # longer titles can be cut off with an ellipsis instead of hiding the time.
  # In split lanes, the time may wrap onto a second line.
  def timetable_entry_title_lines(layout, entry)
    time_lines = layout.entry_lane(entry).last > 1 ? 2 : 1
    height = layout.entry_slots(entry) * Services::TimetableLayout::SLOT_HEIGHT_REM
    available = height - TIMETABLE_ENTRY_GAP_REM - (2 * TIMETABLE_ENTRY_PADDING_REM) - (time_lines * TIMETABLE_ENTRY_TIME_LINE_HEIGHT_REM)
    [(available / TIMETABLE_ENTRY_TITLE_LINE_HEIGHT_REM).floor, 1].max
  end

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
