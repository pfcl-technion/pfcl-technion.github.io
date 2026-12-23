# frozen_string_literal: true

require "minitest/autorun"
require "stringio"
require "tmpdir"

require_relative "../../scripts/external_content/paper_teasers"

class PaperTeasersTest < Minitest::Test
  CREDITS = [
    { "id" => "publication:x", "title" => "Planning in rhoPOMDPs", "authors" => ["A"], "pdf_url" => "https://lab.example/a.pdf" },
    { "title" => "No File", "authors" => ["B"], "pdf_url" => nil }
  ].freeze

  def setup
    @warnings = StringIO.new
  end

  def test_an_unreachable_paper_is_a_warning_and_is_tried_once
    calls = 0
    updates = [
      { "title" => "Post", "papers" => [{ "title" => "Planning in ρPOMDPs" }, { "title" => "No File" }, { "title" => "Unknown" }] },
      { "title" => "Planning in rhoPOMDPs", "publication_id" => "publication:x" }
    ]

    assert_equal({}, render(updates) { calls += 1; raise "offline" })
    assert_equal 1, calls
    assert_includes @warnings.string, "offline"
  end

  def test_papers_with_the_same_title_keep_their_own_picture
    twins = %w[a b].map { |id| { "id" => id, "title" => "Same Title", "authors" => ["A"], "pdf_url" => "https://lab.example/#{id}.pdf" } }
    asked = []
    Dir.mktmpdir do |dir|
      fetcher = ->(url) { asked << url; raise "offline" }
      teasers(dir, twins, fetcher: fetcher).render(%w[a b].map { |id| { "publication_id" => id } })
    end
    assert_equal %w[https://lab.example/a.pdf https://lab.example/b.pdf], asked
  end

  def test_only_allowed_https_sites_are_contacted
    %w[http://lab.example/a.pdf https://other.example/a.pdf file:///etc/passwd].each do |url|
      Dir.mktmpdir do |dir|
        teasers = teasers(dir, [CREDITS.first.merge("pdf_url" => url)])
        assert_equal({}, teasers.render([{ "title" => "Planning in rhoPOMDPs", "publication_id" => "publication:x" }]))
      end
    end
    assert_equal 3, @warnings.string.scan("not on an allowed site").size
  end

  def test_crops_to_the_printed_area_without_the_margin_stamp
    skip "pdftoppm is not installed" unless system("which pdftoppm > /dev/null 2>&1")

    Dir.mktmpdir do |dir|
      result = teasers(dir, CREDITS, fetcher: ->(_url) { sample_pdf }).render([{ "title" => "Planning in rhoPOMDPs", "publication_id" => "publication:x" }])

      assert_equal "", @warnings.string
      assert_equal ["publication:x"], result.keys
      assert File.binread(File.join(dir, result.values.first), 2) == "\xFF\xD8".b, "expected a JPEG"
      assert_path_exists File.join(dir, result.values.first.sub(".jpg", "-small.jpg"))

      pdf = File.join(dir, "sample.pdf")
      File.binwrite(pdf, sample_pdf)
      left, top, width = teasers(dir).send(:crop_box, pdf)
      assert_in_delta 1.7, left, 0.1
      assert_in_delta 1.7, top, 0.1
      assert_in_delta 5.1, width, 0.15
    end
  end

  private

  def render(updates, &fetcher)
    Dir.mktmpdir { |dir| teasers(dir, fetcher: ->(_url) { fetcher.call }).render(updates) }
  end

  def teasers(dir, credits = CREDITS, fetcher: nil)
    PFCL::ExternalContent::PaperTeasers.new(
      credits: credits, allowed_hosts: ["lab.example"], output_dir: dir, warn_io: @warnings, fetcher: fetcher
    )
  end

  # US Letter page: a black block 2 in from the left and top, 4.5 in wide, plus a stamp in the left margin.
  def sample_pdf
    drawing = "144 576 324 72 re f 12 300 14 200 re f"
    objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << >> >>",
      "<< /Length #{drawing.bytesize} >>\nstream\n#{drawing}\nendstream"
    ]
    pdf = +"%PDF-1.4\n"
    offsets = objects.each_with_index.map do |object, index|
      pdf.bytesize.tap { pdf << "#{index + 1} 0 obj\n#{object}\nendobj\n" }
    end
    start = pdf.bytesize
    pdf << "xref\n0 5\n0000000000 65535 f \n" << offsets.map { |offset| format("%010d 00000 n \n", offset) }.join
    pdf << "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n#{start}\n%%EOF\n"
  end
end
