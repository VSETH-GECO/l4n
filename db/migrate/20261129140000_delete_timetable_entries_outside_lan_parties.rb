# Timetable entries must now take place during their LAN party, give or take an
# hour (TimetableEntry::LAN_PARTY_MARGIN). The entries outside of that were
# mistakes made by admins and are deleted. Uses SQL instead of the models, such
# that the migration keeps working if they change.
class DeleteTimetableEntriesOutsideLanParties < ActiveRecord::Migration[8.1]
  def up
    deleted = suppress_messages { select_rows(<<~SQL.squish) }
      DELETE FROM timetable_entries
      USING timetable_categories, timetables, lan_parties
      WHERE timetable_categories.id = timetable_entries.timetable_category_id
        AND timetables.id = timetable_categories.timetable_id
        AND lan_parties.id = timetables.lan_party_id
        AND (timetable_entries.entry_start < lan_parties.event_start - INTERVAL '1 hour'
             OR timetable_entries.entry_end > lan_parties.event_end + INTERVAL '1 hour')
      RETURNING lan_parties.id, timetable_entries.id, timetable_entries.title,
                timetable_entries.entry_start, timetable_entries.entry_end
    SQL

    say "Deleted #{deleted.size} timetable entries outside of their LAN party"
    deleted.each do |lan_party_id, id, title, entry_start, entry_end|
      say "LAN party #{lan_party_id}, entry #{id}: #{title.strip} (#{entry_start} - #{entry_end})", true
    end
  end

  def down
    # The deleted entries can't be restored
  end
end
