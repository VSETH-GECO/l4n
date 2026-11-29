module Services
  # Arranges the entries of each category of the timetable within its column.
  #
  # Overlapping entries are put side by side into lanes, by which the column of
  # the category is widened, such that all entries have the same width. The
  # number of lanes only depends on the entries that can't be overlapped:
  # entries that can be overlapped (`overlappable`) don't get a lane of their
  # own, but other entries are drawn over them if no lane is free.
  #
  # In the order of their start, entries go into the leftmost lane that is free.
  # If none is free, entries that can't be overlapped go into the leftmost lane
  # in which only overlappable entries take place and are drawn over them,
  # while overlappable entries go into the lane with the fewest entries.
  #
  # Entries drawn over others are indented one level further than the most
  # indented of them they overlap in the same lane, such that a strip of each
  # entry below stays visible. Overlappable entries overlapping each other are
  # indented the same way, in the order of their start.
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
        sorted = sort(category_entries)
        overlappable, normal = sorted.partition(&:overlappable)
        @category_lanes[category_id] = count_lanes(normal)
        assign_lanes(sorted, category_lanes(category_id))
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

    # Number of lanes needed such that the given entries never share a lane
    def count_lanes(entries)
      lane_ends = []

      entries.each do |entry|
        lane = lane_ends.index { |lane_end| lane_end <= grid_start(entry) } || lane_ends.size
        lane_ends[lane] = grid_end(entry)
      end

      [lane_ends.size, 1].max
    end

    # Puts the entries, in the order of their start, into lanes as described in
    # the class comment
    def assign_lanes(entries, lane_count)
      placed = []

      entries.each do |entry|
        # The entries in each lane that still take place at the start of the entry
        running = (0...lane_count).map do |lane|
          placed.select { |other| @lanes[other] == lane && grid_end(other) > grid_start(entry) }
        end

        @lanes[entry] = running.index(&:empty?) || fallback_lane(entry, running)
        placed << entry
      end
    end

    def fallback_lane(entry, running)
      if entry.overlappable
        running.each_index.min_by { |lane| [running[lane].size, lane] }
      else
        # Always exists, as there are as many lanes as entries that can't be
        # overlapped take place at the same time
        running.index { |others| others.all?(&:overlappable) }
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
