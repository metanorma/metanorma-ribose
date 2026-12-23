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
      [[:doc, "doc"], [:docx, "docx"], [:html, "html"], [:pdf, "pdf"], [:presentation, "presentation.xml"], [:rxl, "rxl"], [:xml, "xml"]]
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

  it "reads presentation XML for :docx" do
    expect(processor.use_presentation_xml(:docx)).to be true
  end

  it "writes DOCX through Metanorma::Docx for :docx" do
    FileUtils.rm_f "test.docx"
    expect(IsoDoc::Ribose::WordConvert).not_to receive(:new)
    expect(Metanorma::Docx).to receive(:convert)
      .with("<x/>", "test.docx") { |_, out| File.binwrite(out, "PK\x03\x04") }
    processor.output("<x/>", "test.xml", "test.docx", :docx)
    expect(File.binread("test.docx", 2)).to eq "PK"
  ensure
    FileUtils.rm_f "test.docx"
  end

  it "keeps :doc on the legacy WordConvert, not Metanorma::Docx" do
    expect(Metanorma::Docx).not_to receive(:convert)
    converter = instance_double(IsoDoc::Ribose::WordConvert)
    expect(IsoDoc::Ribose::WordConvert).to receive(:new).and_return(converter)
    expect(converter).to receive(:convert).with("test.xml", "<x/>", nil, "test.doc")
    processor.output("<x/>", "test.xml", "test.doc", :doc)
  end
end
