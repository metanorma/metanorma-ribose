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
end
