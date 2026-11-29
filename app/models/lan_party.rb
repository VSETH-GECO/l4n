class LanParty < ApplicationRecord
  # == Attributes ==================================================================

  # == Constants ===================================================================

  # == Associations ================================================================
  has_many :seat_categories, dependent: :destroy
  has_one :seat_map, dependent: :destroy
  has_many :tickets, dependent: :restrict_with_exception
  has_many :tournaments, dependent: :nullify
  has_one :timetable, dependent: :destroy
  has_many :menu_items, dependent: :destroy

  # == Validations =================================================================
  validates :name, presence: true, length: { maximum: 255 }
  validates :sort, presence: true, numericality: { greater_than_or_equal_to: 0, less_than: MAX_PERMITTED_INT, integer_only: true }
  validates_boolean :active
  validates_boolean :sidebar_active
  validates_boolean :timetable_enabled
  validates_boolean :seatmap_enabled
  validates_boolean :users_may_have_multiple_tickets_assigned
  validates :event_start, presence: true
  validates :event_end, presence: true, comparison: { greater_than: :event_start }
  validate :timetable_entries_within_event_times

  # == Hooks =======================================================================
  before_destroy :check_if_deletable, prepend: true

  # == Scopes ======================================================================
  # Active lan parties that haven't ended yet
  scope :active_and_not_over, -> { where(active: true).where(event_end: Time.zone.now..) }

  # == Class Methods ===============================================================

  # == Instance Methods ============================================================
  # For now: not deletable if any tickets are created for the lan_party
  def deleteable?
    tickets.none?
  end

  # == Private Methods =============================================================
  private

  # The timetable entries must take place during the LAN party, give or take
  # TimetableEntry::LAN_PARTY_MARGIN. Only checked for the times being changed,
  # such that existing entries outside of them don't prevent editing anything
  # else.
  def timetable_entries_within_event_times
    return if timetable.nil? || event_start.blank? || event_end.blank?

    entries = timetable.timetable_entries
    entries_too_early = will_save_change_to_event_start? && entries.exists?(entry_start: ...TimetableEntry.earliest_start(self))
    entries_too_late = will_save_change_to_event_end? && entries.where(TimetableEntry.arel_table[:entry_end].gt(TimetableEntry.latest_end(self))).exists?

    errors.add(:event_start, _('LanParty|Timetable entries would start more than an hour before this')) if entries_too_early
    errors.add(:event_end, _('LanParty|Timetable entries would end more than an hour after this')) if entries_too_late
  end

  def check_if_deletable
    throw :abort unless deleteable?
  end
end
