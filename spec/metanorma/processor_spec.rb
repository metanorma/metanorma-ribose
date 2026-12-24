require "spec_helper"
require "metanorma"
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
      [[:doc, "docx"], [:docx, "docx"], [:html, "html"], [:pdf, "pdf"], [:presentation, "presentation.xml"], [:rxl, "rxl"], [:xml, "xml"]]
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

  [%i[doc], %i[docx], %i[doc docx]].each do |formats|
    it "compiles #{formats.join(' and ')} to a .docx and no .doc" do
      File.write("test.adoc", "#{ASCIIDOC_BLANK_HDR}\n== Scope\n\nScope text.\n")
      compiler = Metanorma::Compile.new
      compiler.compile("test.adoc", type: :ribose, extension_keys: formats,
                                    no_install_fonts: true)
      expect(compiler.errors).to be_empty
      expect(File.exist?("test.doc")).to be false
      Zip::File.open("test.docx") do |docx|
        expect(docx.read("word/document.xml")).to include("Scope text.")
      end
    end
  end

  it "renames a .doc output name to .docx" do
    expect(Metanorma::Docx).to receive(:convert).with("<x/>", "test.docx", any_args)
    processor.output("<x/>", "test.xml", "test.doc", :doc)
  end
end
