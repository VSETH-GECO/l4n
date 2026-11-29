# A scheduled event on a Discord server ("guild") that was created for an
# event date by Operations::Discord::SyncEvents.
class DiscordScheduledEvent < ApplicationRecord
  # == Attributes ==================================================================

  # == Constants ===================================================================

  # == Associations ================================================================
  # Nil once the event date was deleted, the sync then deletes the event on Discord
  belongs_to :event_date, optional: true

  # == Validations =================================================================
  validates :guild_id, presence: true
  validates :discord_id, presence: true

  # == Hooks =======================================================================

  # == Scopes ======================================================================
  scope :orphaned, -> { where(event_date_id: nil) }

  # == Class Methods ===============================================================

  # == Instance Methods ============================================================

  # == Private Methods =============================================================
end
