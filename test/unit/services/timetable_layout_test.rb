require 'test_helper'

module Unit
  module Services
    class TimetableLayoutTest < ApplicationTest
      Entry = Struct.new(:entry_start, :entry_end, :timetable_category_id)

      def test_shows_entries_with_padding_rounded_to_full_hours
        layout = build_layout([entry('2026-10-30 18:30', '2026-10-30 21:00'), entry('2026-10-30 19:00', '2026-10-30 21:40')])
        slots = layout.rows.select(&:slot?)

        assert_equal at('2026-10-30 18:00'), slots.first.time
        assert_equal at('2026-10-30 22:45'), slots.last.time
        assert layout.rows.none?(&:gap?)
        assert_includes layout.grid_template_rows, "[end-#{at('2026-10-30 23:00').to_i}]"
      end

      def test_entries_on_full_hours_get_an_empty_hour_around_them
        layout = build_layout([entry('2026-10-30 18:00', '2026-10-30 20:00')])
        slots = layout.rows.select(&:slot?)

        assert_equal at('2026-10-30 17:00'), slots.first.time
        assert_equal at('2026-10-30 20:45'), slots.last.time
      end

      def test_without_entries_shows_whole_timetable
        layout = build_layout([])
        slots = layout.rows.select(&:slot?)

        assert_equal at('2026-10-30 12:00'), slots.first.time
        assert_equal at('2026-11-01 15:45'), slots.last.time
      end

      def test_short_gaps_are_kept
        layout = build_layout([entry('2026-10-30 14:00', '2026-10-30 15:00'), entry('2026-10-30 17:00', '2026-10-30 18:00')])

        assert layout.rows.none?(&:gap?)
        assert_equal 24, layout.rows.count(&:slot?)
      end

      def test_long_gaps_are_collapsed
        layout = build_layout([entry('2026-10-30 22:00', '2026-10-31 01:00'), entry('2026-10-31 10:00', '2026-10-31 11:00')])
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[slot day slot gap slot], types
        gap = layout.rows.find(&:gap?)

        assert_equal at('2026-10-31 02:00'), gap.time
        assert_equal at('2026-10-31 09:00'), gap.end_time
      end

      def test_day_row_after_gap_on_new_day
        layout = build_layout([entry('2026-10-30 20:00', '2026-10-30 22:00'), entry('2026-10-31 10:00', '2026-10-31 11:00')])
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[slot gap day slot], types
        assert_equal Date.new(2026, 10, 30), layout.first_date
      end

      def test_entry_ending_at_midnight_ends_before_day_row
        midnight = at('2026-10-31 00:00').to_i
        entries = [entry('2026-10-30 21:30', '2026-10-31 00:00'), entry('2026-10-30 23:00', '2026-10-31 01:00')]
        layout = build_layout(entries)

        assert_includes layout.grid_template_rows, "[day-#{midnight} end-#{midnight}] var(--timetable-header-height) [time-#{midnight}] "
        assert_equal "time-#{at('2026-10-30 21:30').to_i} / end-#{midnight}", layout.entry_grid_row(entries.first)
      end

      def test_entries_without_overlap_get_a_single_lane
        entries = [entry('2026-10-30 18:00', '2026-10-30 19:00'), entry('2026-10-30 19:00', '2026-10-30 20:00')]
        layout = build_layout(entries)

        assert_equal([[0, 1], [0, 1]], entries.map { |e| layout.entry_lane(e) })
      end

      def test_overlapping_entries_are_split_into_lanes
        entries = [
          entry('2026-10-30 21:30', '2026-10-31 00:00'),
          entry('2026-10-30 23:00', '2026-10-31 01:00'),
          entry('2026-10-31 00:00', '2026-10-31 02:00'), # Fits into the first lane again
          entry('2026-10-31 02:00', '2026-10-31 03:00'), # Starts a new group
          entry('2026-10-30 22:00', '2026-10-30 23:00', 2) # Other category
        ]
        layout = build_layout(entries)

        assert_equal([[0, 2], [1, 2], [0, 2], [0, 1], [0, 1]], entries.map { |e| layout.entry_lane(e) })
      end

      private

      def build_layout(entries)
        ::Services::TimetableLayout.new(start_datetime: at('2026-10-30 12:00'), end_datetime: at('2026-11-01 16:00'), entries: entries)
      end

      def entry(from, to, category_id = 1)
        Entry.new(at(from), at(to), category_id)
      end

      def at(value)
        Time.zone.parse(value)
      end
    end
  end
end
