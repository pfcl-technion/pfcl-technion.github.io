# frozen_string_literal: true

require "minitest/autorun"
require "yaml"

class HeroTest < Minitest::Test
  def setup
    @style_path = File.expand_path("../_sass/pfcl.scss", __dir__)
  end

  def test_medium_hero_anchors_text_at_bottom
    skip unless File.exist?(@style_path)
    content = File.read(@style_path)
    medium_block = content[/&\.is-medium\s*\{.*?\n  \}/m]

    refute_nil medium_block, "Expected an &.is-medium block in _sass/pfcl.scss"
    assert_includes medium_block, "justify-content: flex-end", "Medium hero body must anchor its content at the bottom"
    assert_includes medium_block, "margin-top: auto", "Medium hero container must be pushed to the bottom of the banner"
    assert_includes medium_block, "flex-grow: 0", "Medium hero container must not grow (Bulma's .container flex-grow:1 starves margin-top:auto and re-anchors text at the top)"
    refute_includes medium_block, "align-items: center", "Medium hero must not use the legacy top/center anchor"
  end

  def test_small_hero_keeps_compact_top_anchor
    skip unless File.exist?(@style_path)
    content = File.read(@style_path)
    small_block = content[/&\.is-small\s*\{.*?\n  \}/m]

    refute_nil small_block, "Expected an &.is-small block in _sass/pfcl.scss"
    refute_includes small_block, "margin-top: auto", "Small heroes are compact strips and must stay top-anchored"
    refute_includes small_block, "justify-content: flex-end", "Small heroes are compact strips and must stay top-anchored"
  end

  def test_home_banner_shows_the_technion_and_faculty_logos
    root = File.expand_path("..", __dir__)
    front_matter = YAML.safe_load(File.read(File.join(root, "index.md"), encoding: "UTF-8")[/\A---\r?\n(.*?)\r?\n---/m, 1])
    logos = front_matter.fetch("hero_logos")

    assert_equal ["Technion - Israel Institute of Technology", "The Stephen B. Klein Faculty of Aerospace Engineering"],
                 logos.map { |logo| logo.fetch("name") }
    logos.each do |logo|
      path = File.join(root, logo.fetch("image"))
      assert File.file?(path), "Missing #{logo['image']}"
      assert_equal [logo.fetch("width"), logo.fetch("height")], File.binread(path, 8, 16).unpack("NN")
      assert_operator logo.fetch("letter_top"), :<, logo.fetch("letter_bottom")
      assert_operator logo.fetch("letter_bottom"), :<=, logo.fetch("height")
    end
    assert_includes File.read(File.join(root, "_includes/hero.html")), 'alt="{{ logo.name | escape }}"'
  end

  def test_home_banner_artwork_is_decorative_and_exists
    root = File.expand_path("..", __dir__)
    art = File.read(File.join(root, "index.md"), encoding: "UTF-8")[/^hero_art: (\S+)/, 1]

    refute_nil art
    assert File.file?(File.join(root, art)), "Missing #{art}"
    assert_match(/<img class="pfcl-hero-art"[^\n]*alt=""/, File.read(File.join(root, "_includes/hero.html")))
  end

  def test_home_banner_title_sits_beside_the_logos_on_wide_screens
    block = File.read(@style_path)[/&\.has-hero-art\s*\{.*?\n  \}/m]

    refute_nil block, "Expected an &.has-hero-art block in _sass/pfcl.scss"
    wide = block[/@media screen and \(min-width: 1024px\).*/m]
    assert_match(/\.container \{[^}]*display: flex;/m, wide)
    assert_match(/\.title \{[^}]*order: 1;/m, wide, "The title must follow the logos")
  end

  def test_hero_defaults_to_small_height_across_pages
    hero_include = File.read(File.expand_path("../_includes/hero.html", __dir__))
    assert_includes hero_include, "hero_height | default: 'is-small'", "Hero template should default to is-small"
    refute_includes hero_include, "default: 'is-medium'", "Hero template must not default home page to is-medium"
  end

  def test_content_sheet_overlaps_the_banner_without_covering_or_trapping_the_content
    block = File.read(@style_path)[/^\/\/ ---- Page content sheet.*?\n\}/m]

    refute_nil block, "Expected the content sheet in _sass/pfcl.scss"
    assert_includes block, "margin-top: calc(-1 * var(--sheet-overlap))"
    assert_includes block, "padding-bottom: var(--sheet-overlap)"
    assert_match(/> \* \{\s*position: relative/, block)
    refute_includes block, "z-index:"
  end

  def test_home_banner_gradient_is_measured_from_the_middle
    block = File.read(@style_path)[/&\.has-hero-art\s*\{.*?\n  \}/m]

    assert_equal 3, block.scan(/#\h{6} calc\(50% [+-] min\(\d+%, [\d.]+rem\)\)/).size
  end

  def test_home_banner_drone_stays_inside_the_content_on_ultrawide_screens
    block = File.read(@style_path)[/^  \.pfcl-hero-art\s*\{.*?\n  \}/m]

    assert_match(/left: min\(73%, 50% \+ [\d.]+rem\)/, block)
  end
end
