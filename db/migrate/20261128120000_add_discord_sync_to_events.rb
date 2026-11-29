class AddDiscordSyncToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :events, :discord_guild_id, :string
    add_column :events, :discord_sync_error, :text

    # One Discord scheduled event per event date. The event date reference is
    # nullified (not cascaded) when the date is deleted, so that the sync can
    # still delete the orphaned event on Discord afterwards.
    create_table :discord_scheduled_events do |t|
      t.references :event_date, foreign_key: { on_delete: :nullify }, index: { unique: true }
      t.string :guild_id, null: false
      t.string :discord_id, null: false, index: { unique: true }
      t.string :payload_digest
      t.timestamps
    end
  end
end
