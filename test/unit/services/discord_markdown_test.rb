require 'test_helper'

module Unit
  module Services
    class DiscordMarkdownTest < ApplicationTest
      def test_sanitize_removes_unsupported_markdown
        text = <<~MD
          #### Schedule {{clock}}

          ![Banner](https://example.com/banner.png =300px)
          Bring your ==own== <b>PC</b>.

          ---

          {iframe}(https://www.youtube.com/watch?v=abc)
          **Bold** and [a link](https://example.com)
        MD

        assert_equal "### Schedule\n\nBring your own PC.\n\n**Bold** and [a link](https://example.com)", sanitize(text)
      end

      def test_sanitize_normalizes_line_breaks
        assert_equal "a\n\nb", sanitize("a\r\n\r\n\r\n\r\nb  ")
      end

      def test_shorten_keeps_short_text
        assert_equal 'Short text', shorten('Short text', 50)
      end

      def test_shorten_prefers_paragraph_boundaries
        text = "#{'First paragraph. ' * 3}\n\nSecond paragraph that is too long."

        assert_equal "#{('First paragraph. ' * 3).strip}…", shorten(text, 70)
      end

      def test_shorten_falls_back_to_sentences_and_words
        assert_equal 'One sentence. Two sentences.…', shorten('One sentence. Two sentences. Three sentences here', 40)
        assert_equal 'Lots of words without any…', shorten('Lots of words without any punctuation here', 30)
      end

      def test_shorten_does_not_cut_links
        text = 'Sign up here: [the sign-up form](https://example.com/very/long/path/to/form) please'
        result = shorten(text, 50)

        assert_equal 'Sign up here:…', result
      end

      def test_shorten_closes_formatting
        assert_equal 'Some bold text and…', shorten('Some **bold text and more bold** after', 25)
        assert_equal "```\ncode line\n```…", shorten("```\ncode line\nmore code\nmore\n```", 20)
      end

      def test_shorten_respects_the_limit
        text = Array.new(50) { |i| "Word#{i} **bold#{i}** `code`" }.join(' ')

        (10..120).each do |length|
          assert_operator shorten(text, length).length, :<=, length
        end
      end

      private

      def sanitize(text)
        ::Services::Discord::Markdown.sanitize(text)
      end

      def shorten(text, max_length)
        ::Services::Discord::Markdown.shorten(text, max_length)
      end
    end
  end
end
