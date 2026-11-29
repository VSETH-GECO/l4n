# Timetables use the start and end of their LAN party instead
class RemoveTimesFromTimetables < ActiveRecord::Migration[8.1]
  def change
    remove_column :timetables, :start_datetime, :datetime
    remove_column :timetables, :end_datetime, :datetime
  end
end
