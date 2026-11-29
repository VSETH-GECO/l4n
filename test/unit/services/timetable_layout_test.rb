require 'test_helper'

module Unit
  module Services
    class TimetableLayoutTest < ApplicationTest
      Entry = Struct.new(:entry_start, :entry_end, :timetable_category_id, :overlappable)

      def test_shows_entries_with_padding_rounded_to_full_hours
        layout = build_layout([entry('2026-10-30 18:30', '2026-10-30 21:00'), entry('2026-10-30 19:00', '2026-10-30 21:40')],
                              from: '2026-10-30 18:30', to: '2026-10-30 21:40')
        slots = layout.rows.select(&:slot?)

        assert_equal at('2026-10-30 18:00'), slots.first.time
        assert_equal at('2026-10-30 22:45'), slots.last.time
        assert layout.rows.none?(&:gap?)
        assert_includes layout.grid_template_rows, "[end-#{at('2026-10-30 23:00').to_i}]"
      end

      def test_entries_on_full_hours_get_an_empty_hour_around_them
        layout = build_layout([entry('2026-10-30 18:00', '2026-10-30 20:00')], from: '2026-10-30 18:00', to: '2026-10-30 20:00')
        slots = layout.rows.select(&:slot?)

        assert_equal at('2026-10-30 17:00'), slots.first.time
        assert_equal at('2026-10-30 20:45'), slots.last.time
      end

      def test_without_entries_the_whole_lan_party_is_a_gap_split_into_days
        layout = build_layout([])
        row = ::Services::TimetableLayout::Row

        assert_equal [
          row.new(:gap, at('2026-10-30 12:00'), at('2026-10-31 00:00')),
          row.new(:day, at('2026-10-31 00:00')),
          row.new(:gap, at('2026-10-31 00:00'), at('2026-11-01 00:00')),
          row.new(:day, at('2026-11-01 00:00')),
          row.new(:gap, at('2026-11-01 00:00'), at('2026-11-01 16:00'))
        ], layout.rows
        assert_equal [false, true, false], layout.rows.select(&:gap?).map(&:whole_day?)
      end

      def test_gap_ending_at_midnight_is_followed_by_the_day_row
        layout = build_layout([entry('2026-10-31 01:00', '2026-10-31 02:00')], from: '2026-10-30 12:00', to: '2026-10-31 03:00')
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[gap day slot], types
        assert_equal at('2026-10-31 00:00'), layout.rows.first.end_time
      end

      def test_range_ending_at_midnight_followed_by_a_gap
        midnight = at('2026-10-31 00:00').to_i
        layout = build_layout([entry('2026-10-30 21:00', '2026-10-30 23:30')], from: '2026-10-30 21:00', to: '2026-10-31 06:00')

        assert_equal %i[slot day gap], layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)
        assert_includes layout.grid_template_rows, "[end-#{midnight} day-#{midnight}] var(--timetable-header-height) [gap-#{midnight}] auto "
      end

      def test_without_entries_a_short_lan_party_is_shown
        layout = build_layout([], from: '2026-10-30 12:00', to: '2026-10-30 14:00')
        slots = layout.rows.select(&:slot?)

        assert layout.rows.none?(&:gap?)
        assert_equal at('2026-10-30 12:00'), slots.first.time
        assert_equal at('2026-10-30 13:45'), slots.last.time
      end

      def test_gaps_lead_up_to_the_first_and_away_from_the_last_entry
        layout = build_layout([entry('2026-10-30 18:30', '2026-10-30 21:00')])
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[gap slot gap day gap day gap], types
        assert_equal [at('2026-10-30 12:00'), at('2026-10-30 18:00')], layout.rows.first.to_a.drop(1)
        assert_equal [at('2026-11-01 00:00'), at('2026-11-01 16:00')], layout.rows.last.to_a.drop(1)
        assert_includes layout.grid_template_rows, "[categories] var(--timetable-header-height) [end-#{at('2026-10-30 12:00').to_i} gap-#{at('2026-10-30 12:00').to_i}] auto "
        assert layout.grid_template_rows.end_with?("[end-#{at('2026-11-01 16:00').to_i}]")
      end

      def test_grid_extends_to_a_close_start_and_end_of_the_lan_party
        layout = build_layout([entry('2026-10-30 14:00', '2026-10-30 18:00')], from: '2026-10-30 12:00', to: '2026-10-30 20:15')
        slots = layout.rows.select(&:slot?)

        assert layout.rows.none?(&:gap?)
        assert_equal at('2026-10-30 12:00'), slots.first.time
        assert_equal at('2026-10-30 20:45'), slots.last.time
      end

      def test_no_gap_for_entries_before_the_start_of_the_lan_party
        layout = build_layout([entry('2026-10-30 11:00', '2026-10-30 12:00')], from: '2026-10-30 12:00', to: '2026-10-30 14:00')
        slots = layout.rows.select(&:slot?)

        assert layout.rows.none?(&:gap?)
        assert_equal at('2026-10-30 10:00'), slots.first.time
        assert_equal at('2026-10-30 13:45'), slots.last.time
      end

      def test_lan_party_markers_at_start_and_end
        layout = build_layout([entry('2026-10-30 18:30', '2026-10-30 21:00')])

        assert_equal "end-#{at('2026-10-30 12:00').to_i}", layout.lan_party_start_line
        assert_equal "end-#{at('2026-11-01 16:00').to_i}", layout.lan_party_end_line
      end

      def test_lan_party_markers_are_rounded_to_slots
        layout = build_layout([entry('2026-10-30 12:00', '2026-10-30 23:00')], from: '2026-10-30 11:55', to: '2026-10-30 22:20')

        assert_equal "end-#{at('2026-10-30 12:00').to_i}", layout.lan_party_start_line
        assert_equal "end-#{at('2026-10-30 22:15').to_i}", layout.lan_party_end_line
      end

      def test_lan_party_markers_next_to_gaps_are_rounded_to_slots
        layout = build_layout([entry('2026-10-30 18:30', '2026-10-30 21:00')], from: '2026-10-30 12:20', to: '2026-11-01 15:40')

        assert_equal "end-#{at('2026-10-30 12:15').to_i}", layout.lan_party_start_line
        assert_equal "end-#{at('2026-11-01 15:45').to_i}", layout.lan_party_end_line
      end

      def test_margins_before_and_after_the_lan_party_are_shown
        layout = build_layout([entry('2026-10-30 18:30', '2026-10-30 21:00')], margin: 1.hour)
        slots = layout.rows.select(&:slot?)
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[slot gap slot gap day gap day gap slot], types
        assert_equal at('2026-10-30 11:00'), slots.first.time
        assert_equal at('2026-11-01 16:45'), slots.last.time
        assert_equal "end-#{at('2026-10-30 12:00').to_i}", layout.lan_party_start_line
        assert_equal "end-#{at('2026-11-01 16:00').to_i}", layout.lan_party_end_line
      end

      def test_margins_merge_with_close_entries
        layout = build_layout([entry('2026-10-30 11:00', '2026-10-30 14:00')], from: '2026-10-30 12:00', to: '2026-10-30 16:00', margin: 1.hour)
        slots = layout.rows.select(&:slot?)

        assert layout.rows.none?(&:gap?)
        assert_equal at('2026-10-30 10:00'), slots.first.time
        assert_equal at('2026-10-30 16:45'), slots.last.time
      end

      def test_entry_slots_are_rounded_like_the_grid
        entries = [entry('2026-10-30 18:00', '2026-10-30 19:00'), entry('2026-10-30 18:05', '2026-10-30 20:50', 2)]
        layout = build_layout(entries)

        assert_equal([4, 11], entries.map { |e| layout.entry_slots(e) })
      end

      def test_columns_are_widened_by_their_most_lanes
        entries = [
          entry('2026-10-30 18:00', '2026-10-30 20:00', 1),
          entry('2026-10-30 19:00', '2026-10-30 21:00', 1),
          entry('2026-10-30 19:30', '2026-10-30 20:30', 1),
          entry('2026-10-30 22:00', '2026-10-30 23:00', 1),
          entry('2026-10-30 18:00', '2026-10-30 19:00', 2)
        ]
        layout = build_layout(entries)

        assert_equal [3, 1, 1], [layout.category_lanes(1), layout.category_lanes(2), layout.category_lanes(3)]
      end

      def test_short_gaps_are_kept
        layout = build_layout([entry('2026-10-30 14:00', '2026-10-30 15:00'), entry('2026-10-30 17:00', '2026-10-30 18:00')],
                              from: '2026-10-30 14:00', to: '2026-10-30 18:00')

        assert layout.rows.none?(&:gap?)
        assert_equal 24, layout.rows.count(&:slot?)
      end

      def test_long_gaps_are_collapsed
        layout = build_layout([entry('2026-10-30 22:00', '2026-10-31 01:00'), entry('2026-10-31 10:00', '2026-10-31 11:00')],
                              from: '2026-10-30 22:00', to: '2026-10-31 11:00')
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[slot day slot gap slot], types
        gap = layout.rows.find(&:gap?)

        assert_equal at('2026-10-31 02:00'), gap.time
        assert_equal at('2026-10-31 09:00'), gap.end_time
      end

      def test_day_row_after_gap_on_new_day
        layout = build_layout([entry('2026-10-30 20:00', '2026-10-30 22:00'), entry('2026-10-31 10:00', '2026-10-31 11:00')],
                              from: '2026-10-30 20:00', to: '2026-10-31 11:00')
        types = layout.rows.map(&:type).chunk_while { |a, b| a == b }.map(&:first)

        assert_equal %i[slot gap day gap slot], types
        assert_equal [at('2026-10-30 23:00'), at('2026-10-31 00:00')], layout.rows.find(&:gap?).to_a.drop(1)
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

        assert_equal([0, 0], entries.map { |e| layout.entry_lane(e) })
        assert_equal 1, layout.category_lanes(1)
      end

      def test_overlapping_entries_are_split_into_lanes
        entries = [
          entry('2026-10-30 21:30', '2026-10-31 00:00'),
          entry('2026-10-30 23:00', '2026-10-31 01:00'),
          entry('2026-10-31 00:00', '2026-10-31 02:00'), # Fits into the first lane again
          entry('2026-10-31 02:00', '2026-10-31 03:00'), # Without overlap, in the first lane
          entry('2026-10-30 22:00', '2026-10-30 23:00', 2) # Other category
        ]
        layout = build_layout(entries)

        assert_equal([0, 1, 0, 0, 0], entries.map { |e| layout.entry_lane(e) })
        assert_equal [2, 1], [layout.category_lanes(1), layout.category_lanes(2)]
      end

      private

      # Without the margin around the LAN party by default, which is tested separately
      def build_layout(entries, from: '2026-10-30 12:00', to: '2026-11-01 16:00', margin: 0.hours)
        ::Services::TimetableLayout.new(start_datetime: at(from), end_datetime: at(to), entries: entries, lan_party_margin: margin)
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
