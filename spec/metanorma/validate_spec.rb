require "spec_helper"

RSpec.describe Metanorma::Ribose do
  it "validates document against Metanorma XML schema" do
    Asciidoctor.convert(<<~"INPUT", *OPTIONS)
      = A
      X
      :docfile: test.adoc
      :no-pdf:

      [align=mid-air]
      Para
    INPUT
    messages = JSON.parse(File.read("test.diagnostics.json"))["diagnostics"]
      .map { |d| d["message"] }
    expect(messages).to include(
      a_string_starting_with('element "sections" incomplete; expected element "clause"'),
    )
  end

  it "accepts security and recipient in the bibdata extension" do
    Asciidoctor.convert(<<~INPUT, *OPTIONS)
      = A
      X
      :docfile: test.adoc
      :no-pdf:
      :security: Client Confidential
      :recipient: tbd@example.com

      == Clause
      Para
    INPUT
    messages = JSON.parse(File.read("test.diagnostics.json"))["diagnostics"]
      .map { |d| d["message"] }
    expect(File.read("test.xml"))
      .to include("<recipient>tbd@example.com</recipient>")
    expect(messages.grep(/security|recipient|element "ext"/)).to eq []
  end
end
