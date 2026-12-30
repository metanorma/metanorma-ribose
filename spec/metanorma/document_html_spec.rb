# frozen_string_literal: true

require "spec_helper"
require "metanorma/core/document_html_converter"

RSpec.describe "Ribose through the document HTML engine" do
  let(:presxml) do
    input = <<~INPUT
      = Document title
      Author
      :docfile: test.adoc
      :nodoc:
      :novalid:
      :no-isobib:

      [[scope]]
      == Scope

      Ribose scope paragraph.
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

  it "suppresses LADL and browser markers for type none" do
    html = render_lists('<ol type="none"><li><p>Plain</p></li></ol>')
    list = html[%r{<ol\b.*?</ol>}m]
    expect(list)
      .to match(%r{class="mn-labeled-list"[^>]*>\s*<li>\s*<p>Plain</p>})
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
