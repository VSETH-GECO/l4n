module Services
  module Discord
    # Turns our markdown into the subset Discord renders and shortens it.
    class Markdown
      ELLIPSIS = '…'.freeze

      IMAGE = /!\[[^\]]*\]\([^)]*\)/
      LINK = /\[[^\]]*\]\([^)]*\)/
      # A space before the icon is removed with it, so no double space is left
      ICON = / ?{{[^})]*}}/
      IFRAME = /\{iframe\}\([^)]*\)/
      HIGHLIGHT = /==(.+?)==/
      HTML_TAG = %r{</?[a-z][^>]*>}i
      HORIZONTAL_RULE = /^ {0,3}([-*_])( *\1){2,} *$/
      # Discord only knows headings up to ###
      DEEP_HEADING = /^\#{4,}(?= )/

      # Inline markers that must come in pairs, otherwise everything after an
      # unpaired one is formatted on Discord. Longer markers first.
      PAIRED_MARKERS = ['**', '__', '~~', '||', '`'].freeze
      CODE_FENCE = '```'.freeze
      FENCED_BLOCK = /```.*?```/m

      # Removes what Discord can't render: images, our own extensions ({{icon}}
      # and {iframe}(...)), highlights, HTML and horizontal rules.
      def self.sanitize(text)
        text.to_s
            .gsub("\r\n", "\n")
            .gsub(IMAGE, '')
            .gsub(ICON, '')
            .gsub(IFRAME, '')
            .gsub(HIGHLIGHT, '\1')
            .gsub(HTML_TAG, '')
            .gsub(HORIZONTAL_RULE, '')
            .gsub(DEEP_HEADING, '###')
            .gsub(/[ \t]+$/, '')
            .gsub(/\n{3,}/, "\n\n")
            .strip
      end

      # Sanitizes the text and shortens it to at most max_length characters.
      # It's cut at a paragraph, sentence or word boundary (in this order of
      # preference), never inside a link, and formatting left open by the cut
      # is closed.
      def self.shorten(text, max_length)
        text = sanitize(text)
        return text if text.length <= max_length

        limit = max_length - ELLIPSIS.length
        target = limit

        loop do
          cut = avoid_links(text, cut_position(text, target))
          shortened = close_formatting(text[0, cut].rstrip)
          return shortened + ELLIPSIS if shortened.length <= limit

          # Closing a code block added characters, look for an earlier boundary
          target = cut - (shortened.length - limit)
        end
      end

      def self.cut_position(text, limit)
        candidate = text[0, limit + 1]
        # Don't cut away more than half of the text to reach a nicer boundary
        minimum = limit / 2

        [/\n\n/, /[.!?:](?=\s)/, /\s/].each do |boundary|
          position = last_match_end(candidate, boundary, limit)
          return position if position && position >= minimum
        end

        limit
      end

      # End of the last match of the pattern that ends at or before the limit.
      # For sentences, the punctuation is kept.
      def self.last_match_end(text, pattern, limit)
        positions = []
        text.scan(pattern) { positions << Regexp.last_match.end(0) }
        positions.select { |position| position <= limit }.max
      end

      def self.avoid_links(text, cut)
        text.to_enum(:scan, LINK).each do
          match = Regexp.last_match
          return match.begin(0) if match.begin(0) < cut && match.end(0) > cut
        end

        cut
      end

      def self.close_formatting(text)
        # An unclosed code block is closed, as everything after it would be code
        text = "#{text}\n#{CODE_FENCE}" if text.scan(CODE_FENCE).size.odd?

        PAIRED_MARKERS.each do |marker|
          # Markers inside code blocks don't count, they are masked with
          # placeholders of the same length so that the indexes still match
          masked = text.gsub(FENCED_BLOCK) { |block| "\0" * block.length }
          next if masked.scan(marker).size.even?

          # Drop the last, unpaired marker
          index = masked.rindex(marker)
          text = text[0, index] + text[(index + marker.length)..]
        end

        text.rstrip
      end

      private_class_method :cut_position, :last_match_end, :avoid_links, :close_formatting
    end
  end
end
