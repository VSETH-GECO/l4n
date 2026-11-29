class TimetableEntry < ApplicationRecord
  # == Attributes ==================================================================

  # == Constants ===================================================================
  # How long before the start and after the end of the LAN party entries may take
  # place, e.g. for the entrance opening before the start
  LAN_PARTY_MARGIN = 1.hour

  # == Associations ================================================================
  belongs_to :timetable_category, touch: true
  delegate :timetable, to: :timetable_category

  # == Validations =================================================================
  validates :title, presence: true, length: { maximum: 255 }
  validates :link, length: { maximum: 255 }
  validates :entry_start, presence: true
  validates :entry_end, presence: true, comparison: { greater_than: :entry_start }
  validates_boolean :overlappable
  validate :entry_end_sensible
  validate :within_lan_party_times

  # == Hooks =======================================================================

  # == Scopes ======================================================================

  # == Class Methods ===============================================================
  def self.earliest_start(lan_party)
    lan_party.event_start - LAN_PARTY_MARGIN
  end

  def self.latest_end(lan_party)
    lan_party.event_end + LAN_PARTY_MARGIN
  end

  # == Instance Methods ============================================================

  # == Private Methods =============================================================
  private

  # We want to have at least 1 hour between the start and the end (such that it's
  # properly rendered in the timetable).
  def entry_end_sensible
    # Don't do anything if either of the datetimes is not present
    return if entry_start.blank? || entry_end.blank?

    # Don't do anything if the datetimes are at least one hour apart
    return if entry_end - entry_start >= 1.hour

    errors.add(:entry_end, 'TimetableEntry|End should be at least 1 hour after start')
  end

  # Entries must take place during the LAN party, give or take LAN_PARTY_MARGIN
  def within_lan_party_times
    return if entry_start.blank? || entry_end.blank? || timetable_category.blank?

    earliest_start = self.class.earliest_start(timetable.lan_party)
    latest_end = self.class.latest_end(timetable.lan_party)

    errors.add(:entry_start, _('TimetableEntry|Must not be earlier than %{time}') % { time: I18n.l(earliest_start) }) if entry_start < earliest_start
    errors.add(:entry_end, _('TimetableEntry|Must not be later than %{time}') % { time: I18n.l(latest_end) }) if entry_end > latest_end
  end
end
