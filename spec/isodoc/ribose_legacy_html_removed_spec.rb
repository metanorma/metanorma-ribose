require "spec_helper"

# Phase 1A of the teardown (metanorma/mxg #65): the legacy IsoDoc HTML/CSS
# assets are deleted. HTML output is Metanorma::Ribose::Html::Renderer; the
# legacy IsoDoc::HtmlConvert and WordConvert converters are gone from the
# metanorma-core presentation engine. The DOCX cover logo now lives at
# lib/metanorma/ribose/logo.png.
RSpec.describe "removed legacy IsoDoc HTML and Word stack" do
  let(:root) { File.expand_path("../..", __dir__) }

  it "deletes the legacy lib/isodoc/ribose/html assets" do
    expect(File.exist?(File.join(root, "lib/isodoc/ribose/html"))).to be(false)
    expect(Dir.glob(File.join(root, "lib/isodoc/ribose/**/*.{scss,css,html}")))
      .to be_empty
  end

  it "relocates the DOCX cover logo outside the legacy asset tree" do
    expect(File.file?(File.join(root, "lib/metanorma/ribose/logo.png")))
      .to be(true)
  end

  it "leaves no legacy HTML stylesheet reference in lib or the flavor config" do
    hits = (Dir.glob(File.join(root, "lib/**/*.rb")) +
      [File.join(root, "metanorma.yml")]).select do |f|
      File.read(f, encoding: "UTF-8").match?(
        /html_doc_path|isodoc\/ribose\/html|htmlstyle\.scss/,
      )
    end
    expect(hits).to be_empty
  end

  it "no longer defines the legacy HTML and Word converters" do
    expect([defined?(IsoDoc::HtmlConvert), defined?(IsoDoc::WordConvert),
            defined?(Metanorma::Ribose::Presentation::WordConvert)]).to all(be_nil)
  end
end
