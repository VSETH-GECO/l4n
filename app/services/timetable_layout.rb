module Services
  # Computes the grid rows of the public timetable.
  #
  # Only the hours in which entries take place are shown, plus at least PADDING
  # of empty time before and after them, rounded out to full hours. Empty
  # stretches of at least MIN_GAP are collapsed into a single gap row. Because of
  # the padding, entries never touch a gap row, so two entries on either side of
  # one can't be mistaken for one long entry. Whenever a new day begins, a day
  # row is inserted.
  #
  # Each 15 minute slot starts at a grid line named `time-<epoch>`. Entries end
  # at lines named `end-<epoch>`. These are usually the same line, but they
  # differ where a day or gap row lies in between, so that an entry ending at
  # midnight doesn't stretch over the following day row.
  class TimetableLayout
    SLOT = 15.minutes
    SLOT_HEIGHT = '1.125rem'.freeze
    DAY_ROW_HEIGHT = 'var(--timetable-header-height)'.freeze
    MIN_GAP = 3.hours
    PADDING = 30.minutes

    # For gap rows, `time` is the start and `end_time` the end of the hidden time
    Row = Struct.new(:type, :time, :end_time) do
      def slot?
        type == :slot
      end

      def day?
        type == :day
      end

      def gap?
        type == :gap
      end

      def full_hour?
        slot? && time.min.zero?
      end
    end

    attr_reader :rows
    attr_reader :grid_template_rows

    # `entries` must respond to `entry_start`, `entry_end` and
    # `timetable_category_id`. If there are no entries, the whole range from
    # `start_datetime` to `end_datetime` is shown.
    def initialize(start_datetime:, end_datetime:, entries:)
      @start_datetime = start_datetime
      @end_datetime = end_datetime
      @entries = entries
      build
      assign_lanes
    end

    def first_date
      ranges.first.first.to_date
    end

    def entry_grid_row(entry)
      "time-#{grid_start(entry).to_i} / end-#{grid_end(entry).to_i}"
    end

    # Overlapping entries of the same category are shown side by side. Returns
    # the lane of the entry (0-based) and the number of lanes its group of
    # overlapping entries is split into.
    def entry_lane(entry)
      @lanes.fetch(entry)
    end

    private

    # Visible time ranges as [from, to] pairs, aligned to full hours
    def ranges
      @ranges ||= begin
        intervals = @entries.map { |entry| [(entry.entry_start - PADDING).beginning_of_hour, ceil_hour(entry.entry_end + PADDING)] }
        intervals = [[@start_datetime.beginning_of_hour, ceil_hour(@end_datetime)]] if intervals.empty?

        intervals.sort.each_with_object([]) do |(from, to), merged|
          if merged.any? && from - merged.last.last < MIN_GAP
            merged.last[1] = [merged.last.last, to].max
          else
            merged << [from, to]
          end
        end
      end
    end

    def grid_start(entry)
      entry.entry_start.round_nearest(SLOT.to_i)
    end

    def grid_end(entry)
      entry.entry_end.round_nearest(SLOT.to_i)
    end

    # Splits the entries of each category into groups of (transitively)
    # overlapping entries and puts each entry into the first lane of its group
    # that is free at its start.
    def assign_lanes
      @lanes = {}.compare_by_identity

      @entries.group_by(&:timetable_category_id).each_value do |entries|
        group = []
        lane_ends = []

        entries.sort_by { |entry| [grid_start(entry), grid_end(entry)] }.each do |entry|
          if group.any? && grid_start(entry) >= lane_ends.max
            finish_lane_group(group, lane_ends.size)
            group = []
            lane_ends = []
          end

          lane = lane_ends.index { |lane_end| lane_end <= grid_start(entry) } || lane_ends.size
          lane_ends[lane] = grid_end(entry)
          @lanes[entry] = lane
          group << entry
        end

        finish_lane_group(group, lane_ends.size)
      end
    end

    def finish_lane_group(group, lane_count)
      group.each { |entry| @lanes[entry] = [@lanes[entry], lane_count] }
    end

    def ceil_hour(time)
      floored = time.beginning_of_hour
      floored == time ? time : floored + 1.hour
    end

    def build
      @rows = []
      @tracks = ['[categories] var(--timetable-header-height)']
      @pending_line_names = []
      date = first_date

      ranges.each_with_index do |(from, to), index|
        if index.positive?
          gap_start = ranges[index - 1].last
          add_row(:gap, gap_start, 'auto', ["gap-#{gap_start.to_i}"], end_time: from)
        end

        time = from
        while time < to
          if time.to_date == date
            add_row(:slot, time, SLOT_HEIGHT, ["time-#{time.to_i}", "end-#{time.to_i}"])
          else
            date = time.to_date
            add_row(:day, time, DAY_ROW_HEIGHT, ["day-#{time.to_i}", "end-#{time.to_i}"])
            add_row(:slot, time, SLOT_HEIGHT, ["time-#{time.to_i}"])
          end
          time += SLOT
        end

        @pending_line_names << "end-#{to.to_i}"
      end

      @tracks << "[#{@pending_line_names.join(' ')}]"
      @grid_template_rows = @tracks.join(' ')
    end

    def add_row(type, time, height, line_names, end_time: nil)
      @rows << Row.new(type, time, end_time)
      @tracks << "[#{(@pending_line_names + line_names).join(' ')}] #{height}"
      @pending_line_names = []
    end
  end
end
