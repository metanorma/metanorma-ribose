# frozen_string_literal: true

require "spec_helper"
require "leptris/xml/schematron"

RSpec.describe Metanorma::Ribose do
  let(:rules) do
    path = File.expand_path("../../lib/metanorma/ribose/ribose.sch", __dir__)
    Leptris::XML::Schematron.parse_file(path)
  end

  def document(doctype, flavor: "ribose")
    Leptris::XML.parse(<<~XML)
      <metanorma xmlns="https://www.metanorma.org/ns/standoc" flavor="#{flavor}">
        <bibdata><ext>
          <doctype>#{doctype}</doctype>
          <flavor>#{flavor}</flavor>
        </ext></bibdata>
      </metanorma>
    XML
  end

  it "accepts the document types from the Ribose grammar" do
    types = %w[policy-and-procedures best-practices supporting-document
               report legal directives proposal standard]
    expect(types).to all(satisfy { |type| rules.valid?(document(type)) })
  end

  it "rejects an unknown Ribose document type" do
    expect(rules.valid?(document("unknown"))).to be(false)
  end

  it "leaves other flavors' document types alone" do
    expect(rules.valid?(document("other", flavor: "generic"))).to be(true)
  end
end
