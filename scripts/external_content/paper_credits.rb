# frozen_string_literal: true

module PFCL
  module ExternalContent
    # Finds the authors of papers that a news post quotes by title.
    class PaperCredits
      QUOTED_TITLE = /["“]([^"“”]+)["”]/
      PAPER_POST = /\b(?:papers?|preprints?)\b/i

      def initialize(credits)
        @credits = credits
        @by_title = credits.to_h { |credit| [self.class.title_key(credit.fetch("title")), credit] }
      end

      # Returns [{ "title" => title as quoted in the post, "authors" => [...] }]; unknown papers are left out.
      def for_update(update)
        text = update.fetch("title")
        return [] unless text.match?(PAPER_POST)

        titles = text.scan(QUOTED_TITLE).flatten
        titles.filter_map do |title|
          credit = find(title)
          credit ||= linked_credit(update) if titles.one?
          { "title" => title, "authors" => credit.fetch("authors") } if credit
        end
      end

      # The bibliography entry for a paper title, or nil.
      def find(title)
        @by_title[self.class.title_key(title)]
      end

      def self.title_key(title)
        title.downcase.gsub("ρ", "rho").gsub(/[^[:alnum:]]/, "")
      end

      private

      def linked_credit(update)
        links = Array(update["expanded_urls"]).map(&:downcase)
        @credits.find do |credit|
          [credit["doi"], credit["arxiv"]].compact.any? do |identifier|
            links.any? { |link| link.match?(%r{/#{Regexp.escape(identifier)}(?:v\d+)?(?:\.pdf)?/?\z}) }
          end
        end
      end
    end
  end
end
