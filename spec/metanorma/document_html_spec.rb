# frozen_string_literal: true

require "spec_helper"
require "metanorma/core/document_html_converter"

RSpec.describe "Ribose through the document HTML engine" do
  def presentation_xml(content, attributes: "")
    input = <<~INPUT
      = Document title
      Author
      :docfile: test.adoc
      :nodoc:
      :novalid:
      :no-isobib:
      #{attributes}

      [[scope]]
      == Scope

      #{content}
    INPUT
    xml = Asciidoctor.convert(input, *OPTIONS)
    IsoDoc::Ribose::PresentationXMLConvert.new(presxml_options)
      .convert("test", xml, true)
  end

  it "registers the ribose document model with metanorma-core" do
    expect(Metanorma::Core::Flavors.model_root_class_for(:ribose))
      .to eq(Metanorma::Ribose::Document::Root)
  end

  it "renders a ribose document with the ribose theme" do
    presxml = presentation_xml("Ribose scope paragraph.")
    html = Metanorma::Core::DocumentHtmlConverter.new(:ribose)
      .convert("test", presxml, true)
    expect(html).to include("Ribose scope paragraph.")
    expect(html).to include("#2d1b69")
  end

  def mixed_lists
    <<~XML
      <ol><li><p>Outer</p><ul><li><p>Inner</p></li></ul></li>
        <li><p>Next</p></li></ol>
      <ol><li><p>Restart</p></li></ol>
    XML
  end

  it "prints LADL markers on anonymous items in mixed and sibling lists" do
    expect(markers(render_lists(mixed_lists))).to eq(["a.", "—", "b.", "a."])
  end

  it "preserves the document's custom bullets at each nesting level" do
    metadata = ":presentation-metadata-ul-label-list: ◆, o"
    xml = presentation_xml("* Outer\n** Inner\n* Next", attributes: metadata)
    html = Metanorma::Core::DocumentHtmlConverter.new(:ribose)
      .convert("test", xml, true)
    expect(markers(html)).to eq(%w[◆ o ◆])
  end

  def explicit_markers
    <<~XML
      <ol type="boxed"><li id="box"><fmt-name><span class="fmt-label-boxed">
        <semx element="autonum" source="box">1</semx>
      </span></fmt-name><p>One</p></li></ol>
      <ol type="japanese"><li id="jp"><fmt-name>
        <semx element="autonum" source="jp">一</semx>
      </fmt-name><p>One</p></li></ol>
      <ol type="R%d"><li><fmt-name>R1</fmt-name><p>One</p></li></ol>
    XML
  end

  it "keeps presentation markers for explicit styles outside the profile" do
    expect(markers(render_lists(explicit_markers))).to eq(%w[1 一 R1])
  end

  %w[none nobullet no-bullet].each do |type|
    it "suppresses LADL and browser markers for type #{type}" do
      html = render_lists(%(<ol type="#{type}"><li><p>Plain</p></li></ol>))
      list = html[%r{<ol\b.*?</ol>}m]
      expect(list)
        .to match(%r{class="mn-labeled-list"[^>]*>\s*<li>\s*<p>Plain</p>})
    end
  end

  def markerless_parent
    render_lists(<<~XML)
      <ol id="mn-labeled-list" type="nobullet" start="4">
        <li id="plain"><p>Plain</p>
          <ol type="arabic"><li><p>Nested</p></li></ol>
        </li>
      </ol>
    XML
  end

  it "suppresses browser markers even when the list ID matches the class" do
    tag = markerless_parent[/<ol\b[^>]*>/]
    expect(tag).to include('class="mn-labeled-list"')
  end

  it "keeps nested numbering when the parent suppresses markers" do
    expect(markers(markerless_parent)).to eq(["1."])
  end

  it "counts from an explicit Arabic start and resets the next list" do
    html = render_lists(<<~XML)
      <ol type="arabic" start="4"><li><p>Four</p></li><li><p>Five</p></li></ol>
      <ol type="arabic"><li><p>One</p></li></ol>
    XML
    expect(markers(html)).to eq(%w[4. 5. 1.])
  end

  it "formats a supplied start with the ordered list's LADL sequence" do
    html = render_lists(<<~XML)
      <ol type="roman" start="4"><li><p>Four</p></li><li><p>Five</p></li></ol>
    XML
    expect(markers(html)).to eq(%w[iv. v.])
  end

  def markers(html)
    html.scan(%r{<span class="li-label">([^<]+)</span>}).flatten
  end

  def render_lists(lists)
    xml = <<~XML
      <metanorma xmlns="https://www.metanorma.org/ns/standoc" type="presentation">
        <sections>
          <clause id="lists"><title>Lists</title>
            #{lists}
          </clause>
        </sections>
      </metanorma>
    XML
    Metanorma::Core::DocumentHtmlConverter.new(:ribose)
      .convert("test", xml, true)
  end
end
