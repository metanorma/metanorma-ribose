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

  it "prints LADL markers on anonymous items in mixed and sibling lists" do
    html = Metanorma::Core::DocumentHtmlConverter.new(:ribose)
      .convert("test", list_document, true)
    expect(html.scan(%r{<span class="li-label">([^<]+)</span>}).flatten)
      .to eq(["a.", "—", "b.", "a."])
  end

  def list_document
    <<~XML
      <metanorma xmlns="https://www.metanorma.org/ns/standoc" type="presentation">
        <sections>
          <clause id="lists"><title>Lists</title>
            <ol><li><p>Outer</p><ul><li><p>Inner</p></li></ul></li>
              <li><p>Next</p></li></ol>
            <ol><li><p>Restart</p></li></ol>
          </clause>
        </sections>
      </metanorma>
    XML
  end
end
