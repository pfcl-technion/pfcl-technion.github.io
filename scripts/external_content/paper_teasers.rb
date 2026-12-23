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
      # Showcase picture, and a small copy for cards on the home page.
      SIZES = { "" => 1200, "-small" => 720 }.freeze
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
        @by_title = PaperCredits.new(credits)
        @by_id = credits.to_h { |credit| [credit["id"], credit] }
        @allowed_hosts = allowed_hosts.map(&:downcase)
        @output_dir = output_dir
        @warn_io = warn_io
        @fetcher = fetcher || method(:download)
      end

      # Returns { publication id, or title as quoted in a post => image file name }.
      # Two papers can share a title, so publications are matched by id.
      def render(updates)
        FileUtils.mkdir_p(@output_dir)
        files = {}
        papers(updates).each_with_object({}) do |(key, credit), result|
          url = credit&.fetch("pdf_url", nil)
          next unless url

          files[url] = picture(url) unless files.key?(url)
          result[key] = files[url] if files[url]
        end
      end

      private

      def papers(updates)
        updates.each_with_object({}) do |update, found|
          id = update["publication_id"]
          next found[id] = @by_id[id] if id

          Array(update["papers"]).each { |paper| found[paper.fetch("title")] = @by_title.find(paper.fetch("title")) }
        end
      end

      def picture(url)
        name = Digest::SHA256.hexdigest(url)[0, 16]
        Dir.mktmpdir do |dir|
          pdf = File.join(dir, "paper.pdf")
          File.binwrite(pdf, @fetcher.call(url))
          x, y, width = crop_box(pdf)
          SIZES.each do |suffix, pixels|
            dpi = (pixels / width).round
            run("pdftoppm", "-f", "1", "-l", "1", "-singlefile", "-r", dpi.to_s,
                "-x", (x * dpi).round.to_s, "-y", (y * dpi).round.to_s,
                "-W", pixels.to_s, "-H", (pixels * HEIGHT_RATIO).round.to_s,
                "-jpeg", pdf, File.join(dir, "teaser#{suffix}"))
          end
          SIZES.each_key { |suffix| FileUtils.cp(File.join(dir, "teaser#{suffix}.jpg"), File.join(@output_dir, "#{name}#{suffix}.jpg")) }
        end
        "#{name}.jpg"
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
