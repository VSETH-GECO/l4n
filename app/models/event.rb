class Event < ApplicationRecord
  # == Attributes ==================================================================

  # == Constants ===================================================================
  # Formats libvips can read, so variants can be created. No SVG, which can't be
  # sent to Discord and could contain scripts.
  BANNER_CONTENT_TYPES = ['image/png', 'image/jpeg', 'image/gif', 'image/webp'].freeze

  # == Associations ================================================================
  has_many :event_dates, dependent: :destroy
  accepts_nested_attributes_for :event_dates, reject_if: :all_blank, allow_destroy: true

  # Cropped to 2.5:1, the aspect ratio of Discord event covers
  has_one_attached :banner do |attachable|
    attachable.variant :large, resize_to_fill: [1600, 640], format: :jpeg
    attachable.variant :discord, resize_to_fill: [800, 320], format: :jpeg
  end

  # == Validations =================================================================
  validates :title, presence: true, length: { maximum: 255 }
  # Discord IDs (snowflakes) are numeric
  validates :discord_guild_id, format: { with: /\A\d+\z/ }, allow_nil: true
  validate :discord_description_fits
  validates_boolean :published
  validates :banner, size:         { less_than: 5.megabytes, message: _('File is too large, max. allowed %{size}') % { size: '5MB' } },
                     content_type: { in: BANNER_CONTENT_TYPES, message: _('Event|Must be a PNG, JPEG, GIF or WebP image') }
  validate :minimum_one_date

  # == Hooks =======================================================================
  normalizes :discord_guild_id, with: ->(value) { value.strip.presence }
  # Browsers submit line breaks as \r\n, which would count as two characters
  normalizes :discord_description, with: ->(value) { value.gsub("\r\n", "\n").strip.presence }

  # == Scopes ======================================================================

  # == Class Methods ===============================================================

  # == Instance Methods ============================================================
  def future_dates
    event_dates.future
  end

  def past_dates
    event_dates.past
  end

  def next_date
    future_dates.order('event_dates.start_date ASC').first
  end

  def last_date
    past_dates.order('event_dates.end_date DESC').first
  end

  def discord_description_max_length
    Services::Discord::ScheduledEventPayload.max_text_length(self)
  end

  # == Private Methods =============================================================
  private

  # The limit depends on the length of the link to the event that's appended
  def discord_description_fits
    return if discord_description.blank?

    max_length = discord_description_max_length
    return if discord_description.length <= max_length

    errors.add(:discord_description, _('Event|Is too long (maximum is %{count} characters)') % { count: max_length })
  end

  def minimum_one_date
    errors.add(:event_dates, _('Event|You need to add at least one date')) if event_dates.count < 1 && event_dates.empty?
  end
end
