class AddDiscordDescriptionToEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :events, :discord_description, :text
  end
end
