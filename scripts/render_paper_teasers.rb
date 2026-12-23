#!/usr/bin/env ruby
# frozen_string_literal: true

# Pictures the first page of papers that appear in the generated updates.
# Run after sync_external_content.rb, with the same source folders. Needs pdftoppm (poppler-utils).
# Writes assets/images/teasers/*.jpg and _data/generated/teasers.json; neither is committed.

require "json"
require "optparse"
require "stringio"
require "uri"

require_relative "external_content/config"
require_relative "external_content/json_writer"
require_relative "external_content/paper_teasers"
require_relative "external_content/publication_adapter"

root = File.expand_path("..", __dir__)
roots = {}
OptionParser.new do |parser|
  parser.on("--anpl-root PATH") { |value| roots["anpl"] = value }
  parser.on("--connect-root PATH") { |value| roots["connect"] = value }
end.parse!

config = PFCL::ExternalContent::Config.load(File.join(root, "_data", "external_sources.yml"))
sources = roots.keys.to_h { |id| [id, config.fetch(id)] }
credits = sources.flat_map do |id, source|
  PFCL::ExternalContent::PublicationAdapter.new(
    source: source, root: roots.fetch(id), revision: "", as_of: Date.today, warn_io: StringIO.new
  ).credits
end

data_dir = File.join(root, "_data", "generated")
updates = JSON.parse(File.read(File.join(data_dir, "updates.json"), encoding: "UTF-8"))
showcase = updates.select { |update| update["show_on_showcase"] }.sort_by { |update| update.fetch("date") }.last(20)

teasers = PFCL::ExternalContent::PaperTeasers.new(
  credits: credits,
  allowed_hosts: sources.values.map { |source| URI.parse(source.site_url).host } + ["arxiv.org"],
  output_dir: File.join(root, "assets", "images", "teasers")
).render(showcase)

PFCL::ExternalContent::JsonWriter.write_all(
  File.join(data_dir, "teasers.json") => teasers.transform_values { |name| "/assets/images/teasers/#{name}" }
)
puts "teasers=#{teasers.length}"
