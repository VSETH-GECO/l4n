require 'test_helper'

module Unit
  module Models
    class TimetableEntryTest < ApplicationTest
      setup do
        @lan_party = create_lan_party(event_start: '2026-10-30 12:00', event_end: '2026-11-01 16:00')
        @category = TimetableCategory.create!(timetable: @lan_party.timetable, name: 'Tournaments')
      end

      test 'entries may take place up to an hour before and after the LAN party' do
        assert build_entry('2026-10-30 11:00', '2026-10-30 12:00').valid?
        assert build_entry('2026-11-01 16:00', '2026-11-01 17:00').valid?
      end

      test 'entries must not start more than an hour before the LAN party' do
        entry = build_entry('2026-10-30 10:45', '2026-10-30 12:00')

        assert_not entry.valid?
        assert_not_empty entry.errors[:entry_start]
        assert_empty entry.errors[:entry_end]
      end

      test 'entries must not end more than an hour after the LAN party' do
        entry = build_entry('2026-11-01 16:00', '2026-11-01 17:15')

        assert_not entry.valid?
        assert_not_empty entry.errors[:entry_end]
        assert_empty entry.errors[:entry_start]
      end

      test 'the LAN party times cannot be changed such that entries lie outside of them' do
        build_entry('2026-10-30 12:00', '2026-10-30 14:00').save!
        build_entry('2026-11-01 14:00', '2026-11-01 16:00').save!

        @lan_party.reload.assign_attributes(event_start: Time.zone.parse('2026-10-30 13:30'), event_end: Time.zone.parse('2026-11-01 14:30'))

        assert_not @lan_party.valid?
        assert_not_empty @lan_party.errors[:event_start]
        assert_not_empty @lan_party.errors[:event_end]

        # Within the margin of an hour
        @lan_party.assign_attributes(event_start: Time.zone.parse('2026-10-30 13:00'), event_end: Time.zone.parse('2026-11-01 15:00'))

        assert_predicate @lan_party, :valid?
      end

      test 'entries outside of the LAN party times only block changing those times' do
        entry = build_entry('2026-10-30 08:00', '2026-10-30 10:00')
        entry.save!(validate: false)

        @lan_party.reload.name = 'Renamed'

        assert_predicate @lan_party, :valid?
      end

      test 'the form for a new entry starts at the LAN party' do
        model = ::Operations::Admin::TimetableEntry::Create.new(lan_party_id: @lan_party.id).model

        assert_equal Time.zone.parse('2026-10-30 12:00'), model.entry_start
        assert_equal Time.zone.parse('2026-10-30 13:00'), model.entry_end
      end

      test 'entries can be made overlappable through the form' do
        model = ::Operations::Admin::TimetableEntry::Create.run!(
          lan_party_id:    @lan_party.id,
          timetable_entry: {
            title: 'BGD @ LAN', timetable_category_id: @category.id.to_s, overlappable: '1',
            entry_start: '2026-10-30 12:00', entry_end: '2026-10-30 20:00'
          }
        ).model

        assert_predicate model.reload, :overlappable?
        assert_not build_entry('2026-10-30 12:00', '2026-10-30 13:00').overlappable?
      end

      private

      def build_entry(from, to)
        TimetableEntry.new(timetable_category: @category, title: 'Entry', entry_start: Time.zone.parse(from), entry_end: Time.zone.parse(to))
      end
    end
  end
end
