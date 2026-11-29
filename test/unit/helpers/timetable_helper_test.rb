require 'test_helper'

module Unit
  module Helpers
    class TimetableHelperTest < ApplicationTest
      include ::TimetableHelper

      Entry = Struct.new(:entry_start, :entry_end, :timetable_category_id)

      test 'title lines fit next to the time' do
        entries = [
          entry('2026-10-30 18:00', '2026-10-30 19:00', 1),
          entry('2026-10-30 18:00', '2026-10-30 21:00', 2),
          # Split lanes, where the time may take two lines
          entry('2026-10-30 18:00', '2026-10-30 20:00', 3),
          entry('2026-10-30 19:00', '2026-10-30 20:00', 3)
        ]
        layout = ::Services::TimetableLayout.new(start_datetime: at('2026-10-30 12:00'), end_datetime: at('2026-10-30 23:00'), entries: entries)

        assert_equal([2, 9, 4, 1], entries.map { |e| timetable_entry_title_lines(layout, e) })
      end

      private

      def entry(from, to, category_id)
        Entry.new(at(from), at(to), category_id)
      end

      def at(value)
        Time.zone.parse(value)
      end
    end
  end
end
