# frozen_string_literal: true

require "minitest/autorun"
require "yaml"

class ShowcaseStillTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def setup
    @script = File.read(File.join(ROOT, "scripts", "render_showcase_still.mjs"))
    workflow = YAML.safe_load(File.read(File.join(ROOT, ".github", "workflows", "pages.yml")), aliases: true)
    @steps = workflow["jobs"]["build"]["steps"]
  end

  def index_of(name)
    @steps.index { |step| step["name"] == name } || flunk("pages.yml has no step named #{name}")
  end

  def test_still_showcase_is_rendered_from_the_built_site_before_upload
    assert_operator index_of("Build site (production)"), :<, index_of("Render still showcase")
    assert_operator index_of("Render still showcase"), :<, index_of("Upload artifact")
  end

  def test_a_failed_render_does_not_block_the_deploy
    assert_equal true, @steps[index_of("Render still showcase")]["continue-on-error"]
  end

  def test_pages_need_no_javascript_and_stay_out_of_search_engines
    page = @script[/<!DOCTYPE html>.*?<\/html>/m]
    refute_nil page, "the script must contain the page template"
    refute_includes page, "<script"
    assert_includes page, 'http-equiv="refresh"'
    assert_includes page, 'content="noindex"'
    assert_includes page, 'alt="${escapeHtml(title)}"'
  end

  # The hooks this script relies on in the live showcase.
  def test_live_showcase_still_has_what_the_script_uses
    layout_and_page = File.read(File.join(ROOT, "_layouts", "showcase.html")) + File.read(File.join(ROOT, "showcase.md"))
    %w[showcase-clock showcase-date showcase-slider showcase-title].each { |name| assert_includes layout_and_page, name }
    assert_match(/e\.key === 'p'/, File.read(File.join(ROOT, "assets", "js", "showcase.js")), "the script pauses with the P key")
  end
end
