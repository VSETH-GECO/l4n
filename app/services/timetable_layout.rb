module Services
  # Computes the grid rows of the public timetable.
  #
  # Only the hours in which entries take place are shown, plus at least PADDING
  # of empty time before and after them, rounded out to full hours, and the
  # margin before the start and after the end of the LAN party in which entries
  # may take place as well (TimetableEntry::LAN_PARTY_MARGIN). Empty stretches of
  # at least MIN_GAP are collapsed into a single gap row, including the ones
  # between the start of the LAN party and the first entry and between the last
  # entry and the end. Because of the padding, entries never touch a gap
  # row, so two entries on either side of one can't be mistaken for one long
  # entry. Whenever a new day begins, a day row is inserted, also within gaps,
  # which are split at midnight for that.
  #
  # Each 15 minute slot starts at a grid line named `time-<epoch>`. Entries end
  # at lines named `end-<epoch>`. These are usually the same line, but they
  # differ where a day or gap row lies in between, so that an entry ending at
  # midnight doesn't stretch over the following day row.
  class TimetableLayout
    SLOT = 15.minutes
    SLOT_HEIGHT_REM = 1.125
    SLOT_HEIGHT = "#{SLOT_HEIGHT_REM}rem".freeze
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

      # Gap covering a whole day, from midnight to midnight
      def whole_day?
        gap? && time == time.beginning_of_day && end_time == time.tomorrow.beginning_of_day
      end
    end

    attr_reader :rows
    attr_reader :grid_template_rows

    # `start_datetime` and `end_datetime` are the times of the LAN party.
    # `entries` must respond to `entry_start`, `entry_end` and
    # `timetable_category_id`.
    def initialize(start_datetime:, end_datetime:, entries:, lan_party_margin: ::TimetableEntry::LAN_PARTY_MARGIN)
      @start_datetime = start_datetime
      @end_datetime = end_datetime
      @entries = entries
      @lan_party_margin = lan_party_margin
      build
      assign_lanes
    end

    def first_date
      ranges.first.first.to_date
    end

    # Grid lines at which the start and the end of the LAN party are marked: at
    # their time rounded to a slot or, if that is hidden in a gap, at the full
    # hour next to the gap
    def lan_party_start_line
      marker_line(@start_datetime, @start_datetime.beginning_of_hour)
    end

    def lan_party_end_line
      marker_line(@end_datetime, ceil_hour(@end_datetime))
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

    # Number of slots (rows) the entry spans
    def entry_slots(entry)
      ((grid_end(entry) - grid_start(entry)) / SLOT).to_i
    end

    private

    # Visible time ranges as [from, to] pairs, aligned to full hours. The margins
    # before the start and after the end of the LAN party are always shown: close
    # to an entry, they extend its range, otherwise a gap row leads up to the
    # first or away from the last entry.
    def ranges
      @ranges ||= begin
        intervals = @entries.map { |entry| [(entry.entry_start - PADDING).beginning_of_hour, ceil_hour(entry.entry_end + PADDING)] }
        intervals << [(@start_datetime - @lan_party_margin).beginning_of_hour, ceil_hour(@start_datetime)]
        intervals << [@end_datetime.beginning_of_hour, ceil_hour(@end_datetime + @lan_party_margin)]

        intervals.sort.each_with_object([]) do |(from, to), merged|
          if merged.any? && from - merged.last.last < MIN_GAP
            merged.last[1] = [merged.last.last, to].max
          else
            merged << [from, to]
          end
        end
      end
    end

    def marker_line(time, fallback)
      line = "end-#{time.round_nearest(SLOT.to_i).to_i}"
      @line_names.include?(line) ? line : "end-#{fallback.to_i}"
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
      @line_names = Set.new
      @date = first_date

      ranges.each_with_index do |(from, to), index|
        add_gap(ranges[index - 1].last, from) if index.positive?

        time = from
        while time < to
          add_day_row_if_new_day(time)
          # The line of the slot is also the end of the previous one, unless a
          # day row lies in between, see add_day_row_if_new_day
          line_names = ["time-#{time.to_i}"]
          line_names << "end-#{time.to_i}" unless @rows.last&.day?
          add_row(:slot, time, SLOT_HEIGHT, line_names)
          time += SLOT
        end

        @pending_line_names << "end-#{to.to_i}"
      end

      @tracks << "[#{@pending_line_names.join(' ')}]"
      @line_names.merge(@pending_line_names)
      @grid_template_rows = @tracks.join(' ')
    end

    def add_day_row_if_new_day(time)
      return if time.to_date == @date

      @date = time.to_date
      add_row(:day, time, DAY_ROW_HEIGHT, ["day-#{time.to_i}", "end-#{time.to_i}"])
    end

    # Adds gap rows from `from` to `to`, split at midnight with day rows in
    # between, such that the times in the gap labels are unambiguous
    def add_gap(from, to)
      while from < to
        add_day_row_if_new_day(from)
        segment_end = [from.tomorrow.beginning_of_day, to].min
        add_row(:gap, from, 'auto', ["gap-#{from.to_i}"], end_time: segment_end)
        from = segment_end
      end
    end

    def add_row(type, time, height, line_names, end_time: nil)
      @rows << Row.new(type, time, end_time)
      line_names = (@pending_line_names + line_names).uniq
      @tracks << "[#{line_names.join(' ')}] #{height}"
      @line_names.merge(line_names)
      @pending_line_names = []
    end
  end
end
