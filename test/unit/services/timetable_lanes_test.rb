require 'test_helper'

module Unit
  module Services
    class TimetableLanesTest < ApplicationTest
      Entry = Struct.new(:entry_start, :entry_end, :timetable_category_id, :overlappable)

      test 'overlapping entries are put side by side' do
        entries = [entry('18:00', '20:00'), entry('19:00', '21:00'), entry('20:00', '22:00'), entry('19:00', '20:00', category: 2)]
        lanes = ::Services::TimetableLanes.new(entries)

        assert_equal([0, 1, 0, 0], entries.map { |e| lanes.lane(e) })
        assert_equal([2, 2, 2, 1], entries.map { |e| lanes.lanes(e) })
        assert_equal([0, 0, 0, 0], entries.map { |e| lanes.indent(e) })
        assert_equal [2, 1, 1], [lanes.category_lanes(1), lanes.category_lanes(2), lanes.category_lanes(3)]
      end

      test 'overlappable entries take no lane of their own and indent the entries drawn over them' do
        background = entry('11:00', '21:00', overlappable: true)
        entries = [background, entry('12:00', '13:00'), entry('12:30', '14:00'), entry('21:00', '22:00')]
        lanes = ::Services::TimetableLanes.new(entries)

        assert_equal 2, lanes.category_lanes(1)
        assert_equal [0, 2], [lanes.lane(background), lanes.lanes(background)]
        # The first goes into the free lane, the second over the overlappable entry
        assert_equal([0, 1, 0, 0], entries.map { |e| lanes.lane(e) })
        assert_equal([0, 0, 1, 0], entries.map { |e| lanes.indent(e) })
      end

      test 'earlier entries go into the leftmost free lane, also if they can be overlapped' do
        background = entry('21:30', '23:45', overlappable: true)
        entries = [entry('18:30', '21:00'), entry('19:00', '21:30'), background, entry('23:00', '23:59')]
        lanes = ::Services::TimetableLanes.new(entries)

        assert_equal([0, 1, 0, 1], entries.map { |e| lanes.lane(e) })
        assert_equal([0, 0, 0, 0], entries.map { |e| lanes.indent(e) })
      end

      test 'overlappable entries without a free lane go into the lane with the fewest entries' do
        entries = [entry('18:00', '22:00'), entry('18:00', '20:00', category: 1), entry('18:30', '19:30', overlappable: true),
                   entry('19:00', '21:00', overlappable: true)]
        lanes = ::Services::TimetableLanes.new(entries)

        # Entries starting at the same time are ordered by their end
        assert_equal 2, lanes.category_lanes(1)
        assert_equal([1, 0, 0, 1], entries.map { |e| lanes.lane(e) })
      end

      test 'overlappable entries overlapping each other are indented in the order of their start' do
        later = entry('12:00', '14:00', overlappable: true)
        first = entry('10:00', '20:00', overlappable: true)
        apart = entry('15:00', '16:00', overlappable: true)
        inner = entry('13:00', '13:30')
        lanes = ::Services::TimetableLanes.new([later, first, apart, inner])

        assert_equal([0, 1, 1, 2], [first, later, apart, inner].map { |e| lanes.indent(e) })
        assert_equal [first, later, apart, inner], lanes.drawing_order
      end

      test 'entries drawn over indented entries are indented one level further' do
        first = entry('15:00', '17:00', overlappable: true)
        second = entry('16:00', '19:30', overlappable: true)
        normal = entry('17:30', '20:00')
        lanes = ::Services::TimetableLanes.new([first, second, normal])

        # The normal entry only overlaps the second, which is indented already
        assert_equal([0, 1, 2], [first, second, normal].map { |e| lanes.indent(e) })
      end

      private

      def entry(from, to, category: 1, overlappable: false)
        Entry.new(Time.zone.parse("2026-10-30 #{from}"), Time.zone.parse("2026-10-30 #{to}"), category, overlappable)
      end
    end
  end
end
