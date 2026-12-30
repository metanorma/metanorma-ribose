# frozen_string_literal: true

require "spec_helper"

require "kaleidl"

RSpec.describe "the metanorma-ribose LADL label-style profile" do
  let(:profile_path) do
    File.expand_path("../../lib/metanorma/ribose/label_style.lml", __dir__)
  end

  let(:document) do
    Metanorma::Ribose::Document::Root.from_xml(<<~XML)
      <metanorma xmlns="https://www.metanorma.org/ns/standoc">
        <preface>
          <introduction id="intro">
            <title>Introduction</title>
            <clause id="background"><title>Background</title></clause>
          </introduction>
        </preface>
        <sections>
          <clause id="scope">
            <title>Scope</title>
            <clause id="limits"><title>Limits</title></clause>
          </clause>
        </sections>
      </metanorma>
    XML
  end

  it "loads through Kaleidl.load_profile" do
    profile = Kaleidl.load_profile(profile_path).to_h
    style = profile["instances"].find { |i| i["type"] == "LabelStyle" }
    expect(style["properties"]["name"]).to eq("Ribose Label Style")
    expect(style["properties"]["labellers"]).not_to be_empty
  end

  it "numbers introduction subclauses from zero without advancing the body" do
    labeller = Metanorma::Html::Labeller.new(profile_path, root: document)
    labels = %w[intro background scope limits].map do |id|
      labeller.label_for_id(id)&.value
    end
    expect(labels).to eq([nil, "0.1", "Clause 1", "1.1"])
  end

  def list_labels(types)
    children = []
    types.reverse_each do |type|
      item = { "id" => type, "type" => type, "children" => children }
      children = [{ "id" => "list-#{type}", "type" => "list",
                    "context" => "ListContext", "children" => [item] }]
    end
    clause = { "id" => "scope", "type" => "clause",
               "context" => "ClauseContext", "children" => children }
    tree = { "id" => "doc", "type" => "document",
             "context" => "DocumentContext", "children" => [clause] }
    labels = Kaleidl::Engine.new(Kaleidl.load_profile(profile_path))
      .label(tree).labels_by_element_id
    labels.fetch_values(*types).map(&:value)
  end

  it "uses Ribose punctuation and letter case at each ordered list level" do
    types = (1..4).map { |level| "list_item_ordered_level#{level}" }
    expect(list_labels(types)).to eq(%w[a. 1. i. A.])
  end

  it "uses the Ribose unordered list markers" do
    types = %w[list_item_unordered list_item_unordered_level2
               list_item_unordered_level3]
    expect(list_labels(types)).to eq(%w[o — •])
  end
end
