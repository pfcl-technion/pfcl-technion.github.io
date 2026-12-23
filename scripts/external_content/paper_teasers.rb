# frozen_string_literal: true

require "digest"
require "fileutils"
require "net/http"
require "open3"
require "tmpdir"
require "uri"

require_relative "paper_credits"

module PFCL
  module ExternalContent
    # Pictures the top of the first page of papers shown on the showcase.
    # Every problem is a warning: a paper without a picture simply keeps the group logo.
    class PaperTeasers
      WIDTH = 1200
      HEIGHT_RATIO = 1.05
      SCAN_DPI = 60
      INK = 195
      # Fractions of the page: arXiv's stamp in the left margin, the page number at the bottom, white border kept.
      STAMP = 0.065
      FOOTER = 0.94
      BORDER = 0.035
      MAX_BYTES = 40 * 1024 * 1024
      MAX_REDIRECTS = 3

      def initialize(credits:, allowed_hosts:, output_dir:, warn_io: $stderr, fetcher: nil)
        @credits = PaperCredits.new(credits)
        @allowed_hosts = allowed_hosts.map(&:downcase)
        @output_dir = output_dir
        @warn_io = warn_io
        @fetcher = fetcher || method(:download)
      end

      # Returns { title as shown on the slide => image file name }.
      def render(updates)
        FileUtils.mkdir_p(@output_dir)
        files = {}
        titles(updates).each_with_object({}) do |title, result|
          url = @credits.find(title)&.fetch("pdf_url", nil)
          next unless url

          files[url] = picture(url) unless files.key?(url)
          result[title] = files[url] if files[url]
        end
      end

      private

      def titles(updates)
        updates.flat_map do |update|
          next [update.fetch("title")] if update["publication_id"]

          Array(update["papers"]).map { |paper| paper.fetch("title") }
        end.uniq
      end

      def picture(url)
        name = "#{Digest::SHA256.hexdigest(url)[0, 16]}.jpg"
        Dir.mktmpdir do |dir|
          pdf = File.join(dir, "paper.pdf")
          File.binwrite(pdf, @fetcher.call(url))
          x, y, width = crop_box(pdf)
          dpi = (WIDTH / width).round
          target = File.join(dir, "teaser")
          run("pdftoppm", "-f", "1", "-l", "1", "-singlefile", "-r", dpi.to_s,
              "-x", (x * dpi).round.to_s, "-y", (y * dpi).round.to_s,
              "-W", WIDTH.to_s, "-H", (WIDTH * HEIGHT_RATIO).round.to_s,
              "-jpeg", pdf, target)
          FileUtils.cp("#{target}.jpg", File.join(@output_dir, name))
        end
        name
      rescue StandardError => e
        @warn_io.puts "warning: no teaser for #{url}: #{e.message}"
        nil
      end

      # Left, top and width of the printed area, in inches.
      def crop_box(pdf)
        page = run("pdftoppm", "-f", "1", "-l", "1", "-singlefile", "-r", SCAN_DPI.to_s, "-gray", pdf)
        header = page.match(/\AP5\s+(\d+)\s+(\d+)\s+255\s/n) or raise "unreadable page"
        columns = header[1].to_i
        rows = header[2].to_i
        first = (columns * STAMP).ceil
        left = columns
        right = top = nil
        (0...(rows * FOOTER).floor).each do |row|
          line = page.byteslice(header.end(0) + (row * columns), columns).bytes
          inked = (first...columns).select { |column| line[column] < INK }
          next if inked.empty?

          top ||= row
          left = [left, inked.first].min
          right = [right || 0, inked.last].max
        end
        raise "blank page" unless top

        border = columns * BORDER
        left = [left - border, first].max
        right = [right + border, columns].min
        [left, [top - border, 0].max, right - left].map { |pixels| pixels / SCAN_DPI.to_f }
      end

      def run(*command)
        output, error, status = Open3.capture3(*command, binmode: true)
        raise "#{command.first} failed: #{error.strip}" unless status.success?

        output
      end

      def download(url, redirects = MAX_REDIRECTS)
        uri = URI.parse(url)
        unless uri.is_a?(URI::HTTPS) && @allowed_hosts.include?(uri.host.to_s.downcase)
          raise "address is not on an allowed site"
        end

        body = +"".b
        Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 30) do |http|
          http.request(Net::HTTP::Get.new(uri)) do |response|
            if response.is_a?(Net::HTTPRedirection)
              raise "too many redirects" if redirects.zero?

              return download(URI.join(url, response["location"]).to_s, redirects - 1)
            end
            raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

            response.read_body do |chunk|
              body << chunk
              raise "file is too large" if body.bytesize > MAX_BYTES
            end
          end
        end
        raise "not a PDF" unless body.start_with?("%PDF-")

        body
      end
    end
  end
end
