require "spec_helper"
require "metanorma-core"
require "fileutils"

RSpec.describe Metanorma::Ribose::Processor do
  registry = Metanorma::Registry.instance
  registry.register(Metanorma::Ribose::Processor)

  let(:processor) { registry.find_processor(:ribose) }

  it "registers against metanorma" do
    expect(processor).not_to be nil
  end

  it "registers output formats against metanorma" do
    output = <<~OUTPUT
      [[:doc, "doc"], [:html, "html"], [:pdf, "pdf"], [:presentation, "presentation.xml"], [:rxl, "rxl"], [:xml, "xml"]]
    OUTPUT
    expect(processor.output_formats.sort.to_s).to eq output.strip
  end

  it "registers version against metanorma" do
    expect(processor.version.to_s).to match(%r{^Metanorma::Ribose })
  end

  it "generates IsoDoc XML from a blank document" do
    input = <<~"INPUT"
      #{ASCIIDOC_BLANK_HDR}
    INPUT

    output = strip_guid(<<~"OUTPUT")
        #{blank_hdr_gen}
        <sections/>
      </metanorma>
    OUTPUT

    expect(strip_guid(Nokogiri::XML(processor
      .input_to_isodoc(input, nil)).to_xml))
      .to be_xml_equivalent_to output
  end

end
