# frozen_string_literal: true

require "minitest/autorun"
require "yaml"

class ShowcaseStaticTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def setup
    @script = File.read(File.join(ROOT, "scripts", "render_showcase_static.mjs"))
    workflow = YAML.safe_load(File.read(File.join(ROOT, ".github", "workflows", "pages.yml")), aliases: true)
    @steps = workflow["jobs"]["build"]["steps"]
  end

  def index_of(name)
    @steps.index { |step| step["name"] == name } || flunk("pages.yml has no step named #{name}")
  end

  def test_static_showcase_is_rendered_from_the_built_site_before_upload
    assert_operator index_of("Build site (production)"), :<, index_of("Render static showcase")
    assert_operator index_of("Render static showcase"), :<, index_of("Upload artifact")
  end

  def test_a_failed_render_does_not_block_the_deploy
    assert_equal true, @steps[index_of("Render static showcase")]["continue-on-error"]
  end

  def test_page_stays_out_of_search_engines_and_shows_one_slide_at_a_time
    page = @script[/<!DOCTYPE html>.*?<\/html>/m]
    refute_nil page, "the script must contain the page template"
    assert_includes page, 'content="noindex"'
    assert_includes page, ".showcase-slide { display: none !important; }"
    assert_includes page, ".showcase-slide.is-active { display: flex !important; }"
  end

  def test_page_leaves_out_what_a_weak_display_cannot_draw
    assert_match(/\['animation', 'transition', 'filter', 'box-shadow', 'text-shadow'\]\) rule\.style\.removeProperty/, @script)
    assert_includes @script, "'script, i, .showcase-hero-bg'"
    assert_includes @script, ".showcase-hero-scrim { background: #000a19 !important; }"
  end

  def test_client_script_is_plain_enough_for_light_browsers_and_survives_network_failures
    client = @script[/const CLIENT = `(.*?)\n`;/m, 1]
    refute_nil client, "the script must contain the code that runs on the display"
    refute_match(/=>|\b(const|let|fetch|requestAnimationFrame)\b/, client)
    assert_match(/request\.status === 200 &&.*location\.reload\(\)/, client, "reload only after the new page has arrived")
  end

  # The hooks this script relies on in the live showcase.
  def test_live_showcase_has_what_the_script_uses
    layout_and_page = File.read(File.join(ROOT, "_layouts", "showcase.html")) + File.read(File.join(ROOT, "showcase.md"))
    %w[showcase-clock showcase-date showcase-slider showcase-title showcase-hero-bg showcase-slide-visual].each { |name| assert_includes layout_and_page, name }
    assert_match(/e\.key === 'p'/, File.read(File.join(ROOT, "assets", "js", "showcase.js")), "the script pauses with the P key")
  end
end
