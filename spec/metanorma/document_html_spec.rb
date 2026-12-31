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
    Metanorma::Ribose::Presentation::XMLConvert.new(presxml_options)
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
end
