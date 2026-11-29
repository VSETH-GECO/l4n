class AddOverlappableToTimetableEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :timetable_entries, :overlappable, :boolean, default: false, null: false
  end
end
