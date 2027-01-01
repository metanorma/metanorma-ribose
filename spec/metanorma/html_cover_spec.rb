# frozen_string_literal: true

require "spec_helper"
require "metanorma/core/document_html_converter"

RSpec.describe "Ribose HTML cover" do
  def cover(bibdata)
    xml = <<~XML
      <metanorma xmlns="https://www.metanorma.org/ns/standoc" type="presentation">
        <bibdata type="standard">
          <title language="en" type="main">Title</title>
          <docidentifier primary="true">RS 1</docidentifier>
          #{bibdata}
        </bibdata>
        <sections/>
      </metanorma>
    XML
    html = Metanorma::Core::DocumentHtmlConverter.new(:ribose)
      .convert("test", xml, true)
    section = html[/<div class="title-section">.*?<hr class="cover-sep/m]
    section.gsub(/<[^>]+>/, " ").split.join(" ")
  end

  def publisher(name, abbreviation = nil)
    <<~XML
      <contributor><role type="publisher"/><organization>
        <name>#{name}</name>
        #{"<abbreviation>#{abbreviation}</abbreviation>" if abbreviation}
      </organization></contributor>
    XML
  end

  it "shows the draft note, publisher, classification and recipient" do
    text = cover(<<~XML)
      <date type="updated"><on>2018-10-08</on></date>
      #{publisher('Ribose Group Inc.')}
      <version><draft>3.4</draft></version>
      <ext><doctype>report</doctype><security>unrestricted</security>
        <recipient>comments@example.com</recipient></ext>
    XML
    expect(text).to include("RS 1 (draft 3.4, 2018-10-08)")
    expect(text).to include("Ribose Group Inc. Report")
    expect(text).to include("Classification: unrestricted")
    expect(text).to include("Recipient: comments@example.com")
  end

  it "prefers the publisher abbreviation and leaves out missing lines" do
    text = cover(<<~XML)
      #{publisher('Ribose Asia Limited', 'Ribose')}
      <ext><doctype>standard</doctype></ext>
    XML
    expect(text).to include("Ribose Standard")
    expect(text).not_to match(/draft|Classification|Recipient/)
  end
end
