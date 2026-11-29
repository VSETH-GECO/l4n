module Operations::Admin::TimetableEntry
  class Create < RailsOps::Operation::Model::Create
    schema3 do
      int! :lan_party_id, cast_str: true
      hsh? :timetable_entry do
        str? :title
        str? :link
        str? :timetable_category_id
        str? :entry_start
        str? :entry_end
        boo? :overlappable, cast_str: true
      end
    end

    model ::TimetableEntry

    # The empty form starts at the LAN party, such that admins don't have to page
    # through the date pickers to get there
    def build_model
      super
      return if osparams.timetable_entry.present?

      model.entry_start = lan_party.event_start
      model.entry_end = lan_party.event_start + 1.hour
    end

    def lan_party
      @lan_party ||= ::LanParty.find(osparams.lan_party_id)
    end

    def category_candidates
      lan_party.timetable.timetable_categories
    end
  end
end
