module Services
  # Arranges the entries of each category of the timetable within its column.
  #
  # Overlapping entries are put side by side into lanes, by which the column of
  # the category is widened, such that all entries have the same width. Entries
  # that can be overlapped (`overlappable`) don't get a lane of their own: they
  # are put into the lane in which they overlap the fewest entries and are
  # drawn below them. Entries drawn over them are indented one level further
  # than the most indented of them they overlap in the same lane, such that a
  # strip of each entry below stays visible. Overlappable entries overlapping
  # each other are indented the same way, in the order of their start.
  #
  # Entries must respond to `entry_start`, `entry_end`, `timetable_category_id`
  # and `overlappable`.
  class TimetableLanes
    def initialize(entries)
      @lanes = {}.compare_by_identity
      @indents = {}.compare_by_identity
      @category_lanes = {}
      @drawing_order = []

      entries.group_by(&:timetable_category_id).each do |category_id, category_entries|
        overlappable, normal = category_entries.partition(&:overlappable)
        overlappable = sort(overlappable)
        assign_lanes(category_id, sort(normal))
        place_overlappable(overlappable, normal, category_lanes(category_id))
        assign_indents(overlappable, normal)
        @drawing_order.concat(overlappable, normal)
      end
    end

    # Lane of the entry (0-based) within the column of its category
    def lane(entry)
      @lanes.fetch(entry)
    end

    # Number of lanes of the column of a category
    def category_lanes(category_id)
      @category_lanes.fetch(category_id, 1)
    end

    # Number of lanes the column is divided into for the width of the entry
    def lanes(entry)
      category_lanes(entry.timetable_category_id)
    end

    # How many times the entry is indented, see the class comment
    def indent(entry)
      @indents.fetch(entry)
    end

    # Overlappable entries first, such that they are drawn below the others
    attr_reader :drawing_order

    private

    def sort(entries)
      entries.sort_by { |entry| [grid_start(entry), grid_end(entry)] }
    end

    # Puts each entry into the first lane that is free at its start
    def assign_lanes(category_id, entries)
      lane_ends = []

      entries.each do |entry|
        lane = lane_ends.index { |lane_end| lane_end <= grid_start(entry) } || lane_ends.size
        lane_ends[lane] = grid_end(entry)
        @lanes[entry] = lane
      end

      @category_lanes[category_id] = [lane_ends.size, 1].max
    end

    # Puts each overlappable entry into the lane in which it overlaps the fewest
    # entries, preferring the leftmost
    def place_overlappable(overlappable, normal, lane_count)
      placed = normal.dup

      overlappable.each do |entry|
        @lanes[entry] = (0...lane_count).min_by do |lane|
          [placed.count { |other| overlap_in_lane?(other, entry, lane) }, lane]
        end
        placed << entry
      end
    end

    def assign_indents(overlappable, normal)
      overlappable.each_with_index do |entry, index|
        @indents[entry] = indent_over(overlappable.first(index), entry)
      end

      normal.each do |entry|
        @indents[entry] = indent_over(overlappable, entry)
      end
    end

    # One level more than the most indented of the given entries the entry is
    # drawn over
    def indent_over(entries_below, entry)
      below = entries_below.select { |other| overlap_in_lane?(other, entry, @lanes[entry]) }
      below.map { |other| @indents.fetch(other) + 1 }.max || 0
    end

    def overlap_in_lane?(entry, other, lane)
      @lanes[entry] == lane && grid_start(entry) < grid_end(other) && grid_start(other) < grid_end(entry)
    end

    def grid_start(entry)
      TimetableLayout.round_to_slot(entry.entry_start)
    end

    def grid_end(entry)
      TimetableLayout.round_to_slot(entry.entry_end)
    end
  end
end
