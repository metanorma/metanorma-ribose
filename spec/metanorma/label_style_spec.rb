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

  def clause_labels(children, vocabulary = {})
    clause = { "id" => "scope", "type" => "clause",
               "context" => "ClauseContext", "children" => children }
    tree = { "id" => "doc", "type" => "document",
             "context" => "DocumentContext", "children" => [clause] }
    Kaleidl::Engine.new(Kaleidl.load_profile(profile_path), vocabulary)
      .label(tree).labels_by_element_id
  end

  def note_and_examples
    [{ "type" => "note", "id" => "n" },
     { "type" => "example", "id" => "a" },
     { "type" => "example", "id" => "b" }]
  end

  it "uses the localized cross-reference names without a parent prefix" do
    names = { "note_xref" => "Note", "example_xref" => "Example" }
    labels = clause_labels(note_and_examples, names)
    expect(labels.fetch_values("n", "a", "b").map(&:reference))
      .to eq(["Note", "Example 1", "Example 2"])
  end

  it "numbers a lone note to entry in a term reference" do
    term = { "type" => "subclause", "id" => "term",
             "context" => "SubclauseContext",
             "children" => [{ "type" => "termnote", "id" => "entry-note" }] }
    labels = clause_labels([term], "note_xref" => "Note")
    expect(labels.fetch("entry-note").reference).to eq("Note 1")
  end

  def presentation(xml)
    <<~XML
      <metanorma xmlns="https://www.metanorma.org/ns/standoc" type="presentation">
        <sections>#{xml}</sections>
      </metanorma>
    XML
  end

  def document_labels(xml, **options)
    root = Metanorma::Ribose::Document::Root.from_xml(presentation(xml))
    renderer = Metanorma::Core::Flavors
      .renderer_for(root, format: :html, flavor: :ribose).new
    renderer.generate_full_document(root, **options)
    renderer.numbering
  end

  def nested_list(tag, depth)
    depth.downto(1).reduce("") do |children, level|
      <<~XML
        <#{tag} id="list#{level}">
          <li id="item#{level}"><p>Body</p>#{children}</li>
          <li id="second#{level}"><p>Second</p></li>
        </#{tag}>
      XML
    end
  end

  def item_labels(tag, depth)
    content = nested_list(tag, depth)
    labels = document_labels(%(<clause id="scope">#{content}</clause>))
    (1..depth).map { |i| labels.label_for_id("item#{i}")&.value }
  end

  it "uses Ribose punctuation and letter case at each ordered list level" do
    expect(item_labels("ol", 5)).to eq(%w[a. 1. i. A. I.])
  end

  it "uses the Ribose unordered list markers" do
    expect(item_labels("ul", 4)).to eq(%w[o — • o])
  end

  def custom_and_default_lists
    <<~XML
      <clause id="scope">
        <ol type="R%d"><li id="custom"><p>Custom</p></li></ol>
        <ol><li id="default"><p>Default</p></li></ol>
      </clause>
    XML
  end

  it "only defaults to the nesting sequence when the type is absent" do
    labels = document_labels(custom_and_default_lists)
    expect(%w[custom default].map { |id| labels.label_for_id(id)&.value })
      .to eq([nil, "a."])
  end

  def mixed_sections
    <<~XML
      <clause id="one"><title>Start</title></clause>
      <clause id="two" type="section">
        <title>Details</title>
        <clause id="sub" type="section"><title>Limits</title></clause>
        <clause id="plain"><title>Notes</title></clause>
      </clause>
      <clause id="three"><title>End</title></clause>
    XML
  end

  it "shares clause numbers while naming only typed sections" do
    labels = document_labels(mixed_sections)
    ids = %w[one two sub plain three]
    references = ids.map { |id| labels.label_for_id(id).reference }
    expected = ["Clause 1", "Section 2", "Section 2.1", "2.2", "Clause 3"]
    expect(references).to eq(expected)
  end

  it "keeps the section's own number in a nested autonum marker" do
    expect(document_labels(mixed_sections).number_for_id("sub")).to eq("1")
  end

  it "uses the section vocabulary for both captions and references" do
    names = { "section" => "Part" }
    labels = document_labels(mixed_sections, labeller_profile: profile_path,
                                             labeller_labels: names)
    label = labels.label_for_id("sub")
    expect([label.value, label.reference]).to eq(["Part 2.1", "Part 2.1"])
  end
end
